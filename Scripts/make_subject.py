"""Build the offline subject fallback. See SUBJECT.md for upstream and licenses."""
from hashlib import sha256
from pathlib import Path
import sys

from coremltools.proto import Model_pb2
import numpy as np
from onnx import onnx_ml_pb2


def build(path):
    payload = path.read_bytes()
    if sha256(payload).hexdigest() != "309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8":
        raise ValueError("Unexpected U2-NetP model")
    graph = onnx_ml_pb2.ModelProto.FromString(payload).graph
    weights = {v.name: np.frombuffer(v.raw_data, dtype="<f4").reshape(v.dims) for v in graph.initializer}
    model = Model_pb2.Model(specificationVersion=5)
    desc = model.description
    desc.metadata.shortDescription = "U2-NetP salient object mask, RGB to grayscale"
    desc.metadata.author = "Xuebin Qin et al. / LumaRoll conversion"
    desc.metadata.license = "Apache 2.0. See U2Net.txt and rembg.txt."
    for fields, name in [(desc.input, "photo"), (desc.output, "mask")]:
        im = fields.add(name=name).type.imageType
        im.colorSpace = im.RGB if name == "photo" else im.GRAYSCALE
        im.width = im.height = 320
    net = model.neuralNetwork
    net.preprocessing.add(featureName="photo").scaler.channelScale = 1 / 255

    def layer(name, *inputs):
        return net.layers.add(name=name, input=inputs, output=[name])

    norm = layer("normalized", "photo").scale
    std = np.array([0.229, 0.224, 0.225])
    norm.shapeScale.extend([3, 1, 1])
    norm.scale.floatValue.extend(1 / std)
    norm.hasBias = True
    norm.shapeBias.extend([3, 1, 1])
    norm.bias.floatValue.extend(-np.array([0.485, 0.456, 0.406]) / std)
    nodes = {graph.input[0].name: ("normalized", 3, 320)}
    # This fixed-size export has only whole 2x skip connections and full-size
    # side outputs. Resolve the ONNX shape subgraphs at conversion time.
    for item in graph.node:
        op = item.op_type
        if op not in ("Conv", "Resize", "MaxPool", "Relu", "Add", "Concat", "Sigmoid"):
            continue
        if item.input[0] not in nodes:
            assert op == "Concat"
            continue
        prev, channels, size = nodes[item.input[0]]
        name = "stage" + str(len(nodes))
        attr = {a.name: a for a in item.attribute}
        if op == "Conv":
            w, b = (weights[key] for key in item.input[1:])
            assert w.shape[1] == channels and attr["group"].i == 1
            assert list(attr["strides"].ints) == [1, 1]
            conv = layer(name, prev).convolution
            channels = conv.outputChannels = w.shape[0]
            conv.kernelChannels = w.shape[1]
            conv.nGroups = 1
            conv.kernelSize.extend(w.shape[2:])
            conv.stride.extend([1, 1])
            conv.dilationFactor.extend(attr["dilations"].ints)
            conv.same.SetInParent()
            conv.hasBias = True
            conv.weights.floatValue.extend(w.flatten())
            conv.bias.floatValue.extend(b)
        elif op == "Relu":
            layer(name, prev).activation.ReLU.SetInParent()
        elif op == "MaxPool":
            assert size % 2 == 0
            pool = layer(name, prev).pooling
            pool.type = pool.MAX
            pool.kernelSize.extend([2, 2])
            pool.stride.extend([2, 2])
            pool.valid.SetInParent()
            size //= 2
        elif op == "Resize":
            assert attr["coordinate_transformation_mode"].s == b"pytorch_half_pixel"
            scale = 320 // size if channels == 1 else 2
            resize = layer(name, prev).upsample
            resize.mode = resize.BILINEAR
            resize.linearUpsampleMode = resize.ALIGN_CORNERS_FALSE
            resize.scalingFactor.extend([scale, scale])
            size *= scale
        elif op in ("Add", "Concat"):
            inputs = [nodes[k] for k in item.input]
            assert all(x[2] == size for x in inputs)
            join = layer(name, *(value[0] for value in inputs))
            if op == "Add":
                assert all(x[1] == channels for x in inputs)
                join.add.SetInParent()
            else:
                assert attr["axis"].i == 1
                channels = sum(x[1] for x in inputs)
                join.concat.SetInParent()
        elif op == "Sigmoid":
            assert item.output[0] == graph.output[0].name and channels == 1 and size == 320
            layer(name, prev).activation.sigmoid.SetInParent()
            layer("mask", name).activation.linear.alpha = 255
            return model
        nodes[item.output[0]] = (name, channels, size)
    raise ValueError("No fused output")


if __name__ == "__main__":
    data = build(Path(sys.argv[1])).SerializeToString(deterministic=True)
    (Path(__file__).resolve().parents[1] / "App" / "SubjectMatte.mlmodel").write_bytes(data)
    print(sha256(data).hexdigest())
