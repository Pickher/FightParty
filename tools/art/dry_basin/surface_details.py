"""Rebuild the Dry Basin zoom-detail overlay and the matte metal map surround."""

from pathlib import Path

import numpy as np
from PIL import Image


SIZE = 256
OUTPUT = Path(__file__).resolve().parents[3] / "assets/maps/dry_basin"


def periodic_grain(rng, length, width, angle=0.0):
    """Correlated grain on a torus. Length and width are in texture pixels."""
    frequency = np.fft.fftfreq(SIZE)
    fx, fy = np.meshgrid(frequency, frequency)
    parallel = fx * np.cos(angle) + fy * np.sin(angle)
    across = -fx * np.sin(angle) + fy * np.cos(angle)
    kernel = np.exp(-2 * np.pi**2 * ((length * parallel)**2 + (width * across)**2))
    spectrum = np.fft.fft2(rng.standard_normal((SIZE, SIZE)))
    field = np.fft.ifft2(spectrum * kernel).real
    return (field - field.mean()) / field.std()


def displace_rows(field, displacement):
    """Bend a deposit line in Y without breaking tile continuity."""
    y, x = np.indices(field.shape)
    target = y + displacement
    bottom = np.floor(target).astype(int)
    fraction = target - bottom
    return field[bottom % SIZE, x] * (1 - fraction) + field[(bottom + 1) % SIZE, x] * fraction


def sand_detail():
    rng = np.random.default_rng(41271)
    grains = periodic_grain(rng, 0.90, 0.72)
    silt = periodic_grain(rng, 2.7, 1.4, -0.26)
    threads = periodic_grain(rng, 10.5, 0.90, -0.29)
    threads = displace_rows(threads, 2.3 * periodic_grain(rng, 20, 10))
    deposits = 0.68 + 0.25 * np.tanh(periodic_grain(rng, 20, 12))
    height = 0.76 * grains + 0.48 * silt + deposits * threads
    slope = np.roll(height, (1, 1), axis=(0, 1)) - np.roll(height, (-1, -1), axis=(0, 1))
    relief = 0.85 * slope / slope.std() + 0.22 * grains

    # Shadow and highlight pigments share an almost-neutral hue. Their
    # coverage vanishes on level grains, so either underlying surface reads.
    umber = np.array((38, 40, 41))
    chalk = np.array((211, 208, 195))
    mix = 0.5 + 0.5 * np.tanh(3.5 * relief)
    rgb = umber + (chalk - umber) * mix[..., None]
    alpha = (1 - np.exp(-0.55 * abs(relief))) * np.where(relief > 0, 34, 40)
    rgba = np.dstack((rgb, alpha))
    return Image.fromarray(np.uint8(np.rint(rgba)))


def brushed_surround():
    rng = np.random.default_rng(73106)
    fine_brush = periodic_grain(rng, 12.8, 0.61, -0.12)
    fine_brush = displace_rows(fine_brush, 1.1 * periodic_grain(rng, 24, 15))
    satin = periodic_grain(rng, 4.5, 1.3, -0.19)
    patina = periodic_grain(rng, 21, 8, 0.15)
    grain = periodic_grain(rng, 0.78, 0.73)
    value = 1.12 * fine_brush + 0.68 * satin + 0.76 * patina + 0.50 * grain
    value = 4.65 * np.tanh(value / 4.65)
    base = np.array((37, 49, 60))
    rgb = base + value[..., None] * np.array((0.90, 1.0, 1.10))
    return Image.fromarray(np.uint8(np.rint(rgb)))


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    sand_detail().save(OUTPUT / "detail.png", optimize=True)
    brushed_surround().save(OUTPUT / "surround.png", optimize=True)
