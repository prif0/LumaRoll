"""Rebuild the bundled 2x Core ML network from the two upstream v0.2.5.0 assets.
Run with Python, NumPy and coremltools 8.3.0. See UPSCALING.md and App/RealESRGAN.txt.
"""
from hashlib import sha256
from pathlib import Path
import sys
from zipfile import ZipFile

import numpy as np
from coremltools.proto import Model_pb2 as model_pb

CHECKPOINTS = {
    'realesr-general-x4v3.pth': '8dc7edb9ac80ccdc30c3a5dca6616509367f05fbc184ad95b731f05bece96292',
    'realesr-general-wdn-x4v3.pth': '1641f8c4464b9f097c9fdda5589273713f67cf59f3d909e0bd688f0cee269dca'
}


def tensors(directory, denoise):
    # Only the raw float arrays are needed. Never execute a checkpoint pickle.
    groups = []
    for filename, checksum in CHECKPOINTS.items():
        path = directory / filename
        if sha256(path.read_bytes()).hexdigest() != checksum:
            raise ValueError(filename)
        with ZipFile(path) as source:
            groups.append([np.frombuffer(source.read(f'archive/data/{i}'), dtype='<f4') for i in range(101)])
    data = iter([denoise * strong + (1-denoise) * weak for strong, weak in zip(*groups)])
    for i in range(34):
        count = 48 if i == 33 else 64
        weights = next(data).reshape(count, 3 if i == 0 else 64, 3, 3)
        bias = next(data).reshape(count)
        if i < 33:
            yield weights, bias, next(data).reshape(64)
        else:
            # Fold 2x2 area reduction into the final linear convolution, before clipping.
            # Each original RGB channel has 4 rows and 4 columns of subpixels.
            def reduce(x):
                return x.reshape(3, 2, 2, 2, 2, *x.shape[1:]).mean(axis=(2, 4)).reshape(12, *x.shape[1:])
            yield reduce(weights), reduce(bias), None


def build(directory, denoise=0.0):
    model = model_pb.Model(specificationVersion=5)
    desc = model.description
    desc.metadata.shortDescription = 'Real-ESRGAN general v3, 2x photographic detail'
    desc.metadata.author = 'Xintao Wang et al. / LumaRoll conversion'
    desc.metadata.license = 'BSD-3-Clause. See RealESRGAN.txt'
    for container, name, size in [(desc.input, 'photo', 256), (desc.output, 'result', 512)]:
        image = container.add(name=name).type.imageType
        image.width = image.height = size
        image.colorSpace = image.RGB
    net = model.neuralNetwork
    net.preprocessing.add(featureName='photo').scaler.channelScale = 1 / 255

    def layer(name, *inputs):
        return net.layers.add(name=name, input=inputs, output=[name])

    prev = 'photo'
    for i, (w, b, slopes) in enumerate(tensors(directory, denoise)):
        conv = layer(f'conv{i}', prev).convolution
        conv.outputChannels, conv.kernelChannels = w.shape[:2]
        conv.nGroups = 1
        conv.kernelSize.extend([3, 3])
        conv.stride.extend([1, 1])
        conv.dilationFactor.extend([1, 1])
        conv.same.SetInParent()
        conv.hasBias = True
        conv.weights.floatValue.extend(w.flatten())
        conv.bias.floatValue.extend(b)
        prev = f'conv{i}'
        if slopes is not None:
            layer(f'act{i}', prev).activation.PReLU.alpha.floatValue.extend(slopes)
            prev = f'act{i}'
    residual = layer('detail', prev).reorganizeData
    residual.blockSize = 2
    residual.mode = residual.PIXEL_SHUFFLE
    base = layer('base', 'photo').upsample
    base.scalingFactor.extend([2, 2])
    base.mode = base.NN
    layer('sum', 'detail', 'base').add.SetInParent()
    layer('result', 'sum').activation.linear.alpha = 255.0
    return model


if __name__ == '__main__':
    result = build(Path(sys.argv[1])).SerializeToString(deterministic=True)
    (Path(__file__).resolve().parents[1] / 'App' / 'PhotoDetail.mlmodel').write_bytes(result)
    print(sha256(result).hexdigest())
