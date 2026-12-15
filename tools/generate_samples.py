#!/usr/bin/env python3
"""Generate clean-room placeholder audio (.ogg) and TGA textures for ForeverFX."""

from __future__ import annotations

import io
import math
import struct
import subprocess
import wave
from pathlib import Path
from typing import Callable

ROOT = Path(__file__).resolve().parent.parent
SOUNDS_DIR = ROOT / "assets" / "sounds"
TEXTURES_DIR = ROOT / "assets" / "textures"


def write_tga_rgba(path: Path, width: int, height: int, pixels: list[tuple[int, int, int, int]]) -> None:
    """Write a 32-bit uncompressed RGBA TGA (top-left origin, 8-bit alpha)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    # Header: 18 bytes
    # id_len=0, cmap_type=0, image_type=2 (uncompressed true-color),
    # cmap_spec=5 bytes (0), x_orig=0, y_orig=0, width, height, bpp=32, desc=0x28 (top-left + 8 alpha bits)
    header = struct.pack(
        "<BBBHHBHHHHBB",
        0,      # id length
        0,      # color map type
        2,      # uncompressed true-color
        0, 0, 0,
        0, 0,   # x, y origin
        width,
        height,
        32,     # bits per pixel
        0x28,   # top-left origin + 8-bit alpha
    )
    buf = bytearray(header)
    for r, g, b, a in pixels:
        buf.extend((b & 0xFF, g & 0xFF, r & 0xFF, a & 0xFF))
    path.write_bytes(buf)


def clamp_byte(v: float) -> int:
    return max(0, min(255, int(round(v))))


def make_icon_tga(path: Path) -> None:
    """64x64 glowing golden-amber diamond emblem."""
    w = h = 64
    cx = cy = (w - 1) / 2.0
    pixels: list[tuple[int, int, int, int]] = []
    for y in range(h):
        for x in range(w):
            dx = (x - cx) / (w / 2.0)
            dy = (y - cy) / (h / 2.0)
            dist = math.hypot(dx, dy)
            angle = math.atan2(dy, dx)
            # 4-point star + outer ring glow
            star = (abs(dx) ** 0.72 + abs(dy) ** 0.72)
            ring = abs(dist - 0.76)

            alpha = 0.0
            r, g, b = 255, 200, 64

            # Soft outer badge
            if dist <= 0.92:
                bg = max(0.0, 1.0 - (dist / 0.92) ** 2.5)
                alpha = max(alpha, bg * 0.45)
                r, g, b = 48, 30, 12

            # Outer ring
            if ring < 0.09:
                t = 1.0 - ring / 0.09
                alpha = max(alpha, t * 0.95)
                r = int(255 * t + r * (1 - t))
                g = int(195 * t + g * (1 - t))
                b = int(60 * t + b * (1 - t))

            # Inner 4-point star
            if star < 0.72:
                core = 1.0 - (star / 0.72)
                glow = min(1.0, core * 1.4)
                alpha = max(alpha, glow)
                r = int(255)
                g = int(210 + 45 * core)
                b = int(80 + 160 * (core ** 2))

            # Subtle diagonal rays
            ray = math.exp(-((abs(math.sin(angle * 2.0))) ** 2) * 18.0) * max(0.0, 1.0 - dist)
            if ray > 0.05:
                alpha = min(1.0, max(alpha, ray * 0.65))

            pixels.append((clamp_byte(r), clamp_byte(g), clamp_byte(b), clamp_byte(alpha * 255)))
    write_tga_rgba(path, w, h, pixels)


def make_spark_tga(path: Path) -> None:
    """64x64 crisp white 4-point spark icon (tintable via SetVertexColor)."""
    w = h = 64
    cx = cy = (w - 1) / 2.0
    pixels: list[tuple[int, int, int, int]] = []
    for y in range(h):
        for x in range(w):
            dx = abs(x - cx) / (w / 2.0)
            dy = abs(y - cy) / (h / 2.0)
            star = (dx ** 0.58 + dy ** 0.58)
            dist = math.hypot(dx, dy)
            alpha = 0.0
            if star < 0.85:
                alpha = max(alpha, (1.0 - star / 0.85) ** 1.15)
            if dist < 0.45:
                alpha = max(alpha, (1.0 - dist / 0.45) ** 1.5)
            pixels.append((255, 255, 255, clamp_byte(min(1.0, alpha) * 255)))
    write_tga_rgba(path, w, h, pixels)


def make_streak_star_tga(path: Path) -> None:
    """256x256 4x4 flipbook (16 frames of 64x64) rotating 6-point glowing burst."""
    cols = rows = 4
    cell = 64
    w = cols * cell
    h = rows * cell
    pixels: list[tuple[int, int, int, int]] = [(0, 0, 0, 0)] * (w * h)

    for frame in range(16):
        fc = frame % cols
        fr = frame // cols
        theta0 = (frame / 16.0) * (2.0 * math.pi / 3.0)
        pulse = 0.88 + 0.12 * math.sin((frame / 16.0) * 2.0 * math.pi)
        c_off = (cell - 1) / 2.0

        for ly in range(cell):
            for lx in range(cell):
                dx = (lx - c_off) / (cell / 2.0)
                dy = (ly - c_off) / (cell / 2.0)
                dist = math.hypot(dx, dy)
                if dist > 0.98:
                    continue
                ang = math.atan2(dy, dx) - theta0
                # 6-point star radial radius
                star_r = (0.42 + 0.38 * (0.5 + 0.5 * math.cos(6.0 * ang))) * pulse
                alpha = 0.0
                if dist <= star_r:
                    core = 1.0 - (dist / max(0.01, star_r))
                    alpha = min(1.0, 0.5 + 0.7 * core)
                # Outer soft halo
                halo = math.exp(-((dist / (0.55 * pulse)) ** 2) * 3.0) * 0.55
                alpha = min(1.0, max(alpha, halo))
                if alpha > 0.01:
                    gx = fc * cell + lx
                    gy = fr * cell + ly
                    pixels[gy * w + gx] = (255, 255, 255, clamp_byte(alpha * 255))

    write_tga_rgba(path, w, h, pixels)


def synth_ogg(path: Path, sample_fn: Callable[[float], float], duration: float) -> None:
    """Synthesize a clean mono Ogg Vorbis clip from a Python waveform function."""
    path.parent.mkdir(parents=True, exist_ok=True)
    sr = 44100
    n = int(sr * duration)
    pcm = bytearray()
    for i in range(n):
        t = i / sr
        val = max(-0.98, min(0.98, sample_fn(t)))
        pcm.extend(struct.pack("<h", int(val * 32767)))

    wav_buf = io.BytesIO()
    with wave.open(wav_buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm)

    cmd = [
        "ffmpeg",
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-f",
        "wav",
        "-i",
        "pipe:0",
        "-c:a",
        "libvorbis",
        "-q:a",
        "4",
        str(path),
    ]
    subprocess.run(cmd, input=wav_buf.getvalue(), check=True)


def env_attack_decay(t: float, attack: float, decay: float) -> float:
    a = min(1.0, t / max(1e-4, attack))
    return a * math.exp(-t * decay)


def square_ish(phase: float) -> float:
    return (math.sin(phase) + 0.33 * math.sin(3.0 * phase) + 0.2 * math.sin(5.0 * phase)) * 0.72


def generate_all() -> None:
    print("Generating TGA textures...")
    make_icon_tga(TEXTURES_DIR / "Icon.tga")
    make_spark_tga(TEXTURES_DIR / "spark.tga")
    make_streak_star_tga(TEXTURES_DIR / "streak-star.tga")

    tau = 2.0 * math.pi

    def arp(t: float, notes: list[float], step: float, decay: float, sq: bool = False) -> float:
        idx = min(len(notes) - 1, int(t / step))
        lt = t - idx * step
        f = notes[idx]
        w = square_ish(tau * f * t) if sq else (math.sin(tau * f * t) + 0.35 * math.sin(2.0 * tau * f * t))
        return 0.55 * env_attack_decay(lt, 0.006, decay) * w

    # (relative path under assets/sounds, waveform function, duration_s)
    clips: list[tuple[str, Callable[[float], float], float]] = [
        # Default (Modern) pack
        ("default/crit/crit_chime_01.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.005, 7.0) * (math.sin(tau * 660 * t) + 0.5 * math.sin(tau * 990 * t) + 0.25 * math.sin(tau * 1320 * t)),
         0.38),
        ("default/crit/crit_impact_02.ogg",
         lambda t: 0.6 * env_attack_decay(t, 0.004, 9.0) * (math.sin(tau * (520 + 280 * t) * t) + 0.45 * math.sin(tau * 1040 * t)),
         0.34),
        ("default/crit/crit_flair_03.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.005, 6.0) * (math.sin(tau * 587.33 * t) + 0.6 * math.sin(tau * 880 * t) + 0.35 * math.sin(tau * 1174.66 * t)),
         0.42),
        ("default/small/small_tick_01.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.003, 18.0) * (math.sin(tau * 920 * t) + 0.3 * math.sin(tau * 1380 * t)),
         0.16),
        ("default/small/small_zing_02.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.003, 16.0) * math.sin(tau * (800 + 600 * t) * t),
         0.18),
        ("default/hurt/hurt_thud_01.ogg",
         lambda t: 0.7 * env_attack_decay(t, 0.004, 8.0) * (math.sin(tau * (190 - 90 * t) * t) + 0.4 * math.sin(tau * 95 * t)),
         0.38),
        ("default/hurt/hurt_alarm_02.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.005, 5.0) * (math.sin(tau * 310 * t) * math.sin(tau * 9 * t) + 0.5 * math.sin(tau * 220 * t)),
         0.45),
        ("default/kill/kill_fanfare_01.ogg",
         lambda t: 0.48 * env_attack_decay(t, 0.008, 4.0) * (math.sin(tau * 523.25 * t) + 0.55 * math.sin(tau * 659.25 * t) + 0.55 * math.sin(tau * 783.99 * t) + 0.4 * math.sin(tau * 1046.5 * t)),
         0.65),
        ("default/kill/kill_finish_02.ogg",
         lambda t: arp(t, [587.33, 880.0], 0.14, 5.5, sq=False),
         0.55),
        ("default/dodge/dodge_whoosh_01.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.005, 11.0) * math.sin(tau * (420 + 900 * t) * t),
         0.24),
        ("default/dodge/parry_clang_01.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.002, 9.0) * (math.sin(tau * 1180 * t) + 0.5 * math.sin(tau * 1760 * t) + 0.3 * math.sin(tau * 2490 * t)),
         0.34),
        ("default/death/death_bell_01.ogg",
         lambda t: 0.6 * env_attack_decay(t, 0.01, 2.5) * (math.sin(tau * 220 * t) + 0.5 * math.sin(tau * 164.81 * t) + 0.25 * math.sin(tau * 110 * t)),
         1.10),
        ("default/milestone/milestone_cheer_01.ogg",
         lambda t: arp(t, [523.25, 659.25, 783.99, 1046.5], 0.14, 3.5, sq=False),
         0.90),
        ("default/streak/streak_loop_01.ogg",
         lambda t: 0.36 * min(1.0, t / 0.05) * min(1.0, (3.0 - t) / 0.05) * (
             math.sin(tau * 440 * t) * (0.5 + 0.5 * math.sin(tau * 4 * t))
             + 0.45 * math.sin(tau * 659.25 * t) * (0.5 + 0.5 * math.sin(tau * 2 * t))
             + 0.3 * math.sin(tau * 220 * t)
         ),
         3.00),

        # Arcade pack
        ("arcade/crit/arcade_crit_01.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.003, 6.0) * square_ish(tau * (440 + 880 * t) * t),
         0.34),
        ("arcade/crit/arcade_crit_02.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.003, 8.0) * square_ish(tau * (1200 - 700 * t) * t),
         0.30),
        ("arcade/crit/arcade_bonus_03.ogg",
         lambda t: arp(t, [987.77, 1318.51], 0.10, 6.0, sq=True),
         0.40),
        ("arcade/small/arcade_small_01.ogg",
         lambda t: 0.48 * env_attack_decay(t, 0.002, 18.0) * square_ish(tau * 980 * t),
         0.14),
        ("arcade/small/arcade_small_02.ogg",
         lambda t: 0.48 * env_attack_decay(t, 0.002, 16.0) * square_ish(tau * 1280 * t),
         0.15),
        ("arcade/hurt/arcade_hurt_01.ogg",
         lambda t: 0.58 * env_attack_decay(t, 0.004, 7.0) * square_ish(tau * (240 - 120 * t) * t),
         0.36),
        ("arcade/hurt/arcade_hurt_02.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.004, 6.0) * square_ish(tau * (330 + 60 * math.sin(tau * 10 * t)) * t),
         0.42),
        ("arcade/kill/arcade_kill_01.ogg",
         lambda t: arp(t, [523.25, 659.25, 783.99, 1046.5], 0.12, 4.5, sq=True),
         0.72),
        ("arcade/kill/arcade_kill_02.ogg",
         lambda t: arp(t, [659.25, 783.99, 1318.51, 1046.5, 1174.66, 1567.98], 0.09, 5.0, sq=True),
         0.75),
        ("arcade/dodge/arcade_dodge_01.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.003, 12.0) * square_ish(tau * (500 + 1100 * t) * t),
         0.22),
        ("arcade/dodge/arcade_parry_01.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.002, 10.0) * square_ish(tau * 1480 * t),
         0.28),
        ("arcade/death/arcade_death_01.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.008, 3.0) * square_ish(tau * (380 - 260 * t) * t),
         0.95),
        ("arcade/milestone/arcade_milestone_01.ogg",
         lambda t: arp(t, [587.33, 739.99, 880.0, 1174.66], 0.13, 3.5, sq=True),
         0.85),
        ("arcade/streak/arcade_streak_loop_01.ogg",
         lambda t: 0.36 * min(1.0, t / 0.04) * min(1.0, (3.0 - t) / 0.04) * square_ish(
             tau * ([440, 554.37, 659.25, 880][int(t * 8) % 4]) * t
         ),
         3.00),
    ]

    print(f"Generating {len(clips)} placeholder .ogg clips via ffmpeg...")
    for rel, fn, dur in clips:
        synth_ogg(SOUNDS_DIR / rel, fn, dur)

    print("Sample assets generated successfully.")


if __name__ == "__main__":
    generate_all()
