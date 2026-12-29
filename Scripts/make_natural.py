"""Convert nagadomi/waifu2x upconv_7 photo noise0 to Core ML. See UPSCALING.md."""
from hashlib import sha256
import json
from pathlib import Path
import sys

import numpy as np
from coremltools.proto import Model_pb2


def build(path):
    payload = path.read_bytes()
    if sha256(payload).hexdigest() != 'cf5e291d6888ef6156d180f92744a0245d93426e1f4565e66ec46c981f379acd':
        raise ValueError("Unexpected photo weights")
    params = json.loads(payload)
    model = Model_pb2.Model(specificationVersion=5)
    desc = model.description
    desc.metadata.shortDescription = 'waifu2x upconv_7 photo noise0, 2x photographic detail'
    desc.metadata.author = 'nagadomi / LumaRoll conversion'
    desc.metadata.license = 'MIT. See Waifu2x.txt'
    for container, name, size in [(desc.input, 'photo', 256), (desc.output, 'result', 512)]:
        image = container.add(name=name).type.imageType
        image.width = image.height = size
        image.colorSpace = image.RGB
    net = model.neuralNetwork
    net.preprocessing.add(featureName='photo').scaler.channelScale = 1 / 255

    def layer(name, source):
        return net.layers.add(name=name, input=[source], output=[name])

    prev = 'photo'
    for i, item in enumerate(params):
        weights = np.array(item['weight'], dtype='f')
        bias = np.array(item['bias'], dtype='f')
        if i == 6:
            # The original stride-2 transposed convolution is four subpixel
            # kernels per channel. Interleave after convolution. Keeping the
            # same tile size is safe because the app discards the halo.
            kernel = np.zeros((12, 256, 3, 3), dtype='f')
            for y in range(4):
                for x in range(4):
                    a, b = (y+1) % 2, (x+1) % 2
                    kernel[2*a+b::4, :, (3+a-y)//2, (3+b-x)//2] = weights[:, :, y, x].T
            weights = kernel
            bias = bias.repeat(4)
        conv = layer(f'conv{i}', prev).convolution
        conv.outputChannels, conv.kernelChannels = weights.shape[:2]
        conv.nGroups = 1
        conv.kernelSize.extend([3, 3])
        conv.stride.extend([1, 1])
        conv.dilationFactor.extend([1, 1])
        conv.same.SetInParent()
        conv.hasBias = True
        conv.weights.floatValue.extend(weights.flatten())
        conv.bias.floatValue.extend(bias)
        prev = f'conv{i}'
        if i < 6:
            layer(f'act{i}', prev).activation.leakyReLU.alpha = 0.1
            prev = f'act{i}'
    shuffle = layer('detail', prev).reorganizeData
    shuffle.blockSize = 2
    shuffle.mode = shuffle.PIXEL_SHUFFLE
    layer('result', 'detail').activation.linear.alpha = 255
    return model


if __name__ == '__main__':
    result = build(Path(sys.argv[1])).SerializeToString(deterministic=True)
    (Path(__file__).resolve().parents[1] / 'App' / 'PhotoNatural.mlmodel').write_bytes(result)
    print(sha256(result).hexdigest())
