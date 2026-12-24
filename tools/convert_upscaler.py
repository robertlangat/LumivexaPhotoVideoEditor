"""Convert Real-ESRGAN `realesr-general-x4v3` (BSD-3-Clause) to Core ML.

usage: convert_upscaler.py realesr-general-x4v3.pth out.mlpackage
needs: torch, coremltools
"""
import sys
import coremltools as ct
import numpy as np
import torch
from torch import nn
import torch.nn.functional as F

TILE = 256


class SRVGGNetCompact(nn.Module):
    def __init__(self, feat=64, conv=32, scale=4):
        super().__init__()
        self.scale = scale
        body = [nn.Conv2d(3, feat, 3, 1, 1), nn.PReLU(num_parameters=feat)]
        for _ in range(conv):
            body += [nn.Conv2d(feat, feat, 3, 1, 1), nn.PReLU(num_parameters=feat)]
        body += [nn.Conv2d(feat, 3 * scale * scale, 3, 1, 1)]
        self.body = nn.ModuleList(body)
        self.upsampler = nn.PixelShuffle(scale)

    def forward(self, x):
        out = x
        for layer in self.body:
            out = layer(out)
        out = self.upsampler(out) + F.interpolate(x, scale_factor=self.scale, mode="nearest")
        return torch.clamp(out, 0, 1) * 255.0


net = SRVGGNetCompact()
state = torch.load(sys.argv[1], map_location="cpu", weights_only=True)
net.load_state_dict(state.get("params_ema", state.get("params", state)))
net.eval()
example = torch.rand(1, 3, TILE, TILE)
traced = torch.jit.trace(net, example)
model = ct.convert(
    traced,
    inputs=[ct.ImageType(name="image", shape=example.shape, scale=1 / 255.0, color_layout=ct.colorlayout.RGB)],
    outputs=[ct.ImageType(name="upscaled", color_layout=ct.colorlayout.RGB)],
    minimum_deployment_target=ct.target.iOS17,
    compute_precision=ct.precision.FLOAT16,
    convert_to="mlprogram",
)
model.author = "Xintao Wang et al. (Real-ESRGAN), converted for Lumivexa"
model.license = "BSD-3-Clause"
model.short_description = "4x image restoration and upscaling, 256 px RGB tiles in, 1024 px out."
model.save(sys.argv[2])
