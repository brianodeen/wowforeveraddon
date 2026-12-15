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


def make_chip_tga(path: Path) -> None:
    """64x64 crisp white pixel-art microchip IC with pins (tintable via SetVertexColor)."""
    w = h = 64
    grid = 16
    cell = w // grid
    pixels: list[tuple[int, int, int, int]] = [(0, 0, 0, 0)] * (w * h)

    def set_block(gx: int, gy: int, alpha: int = 255) -> None:
        for py in range(gy * cell, (gy + 1) * cell):
            for px in range(gx * cell, (gx + 1) * cell):
                pixels[py * w + px] = (255, 255, 255, alpha)

    # Pins on top/bottom/left/right
    for p in (4, 6, 9, 11):
        set_block(p, 1, 220)
        set_block(p, 2, 240)
        set_block(p, 13, 240)
        set_block(p, 14, 220)
        set_block(1, p, 220)
        set_block(2, p, 240)
        set_block(13, p, 240)
        set_block(14, p, 220)

    # Outer IC package frame (3..12)
    for gy in range(3, 13):
        for gx in range(3, 13):
            if gy in (3, 12) or gx in (3, 12):
                set_block(gx, gy, 255)
            elif gy in (5, 10) or gx in (5, 10):
                set_block(gx, gy, 110)

    # Inner silicon die core (6..9)
    for gy in range(6, 10):
        for gx in range(6, 10):
            set_block(gx, gy, 255)

    write_tga_rgba(path, w, h, pixels)


def make_robot_overclock_tga(path: Path) -> None:
    """256x256 4x4 flipbook (16 frames of 64x64) pixel-art CRT robot head."""
    cols = rows = 4
    cell = 64
    grid = 16
    px_sz = cell // grid
    w = cols * cell
    h = rows * cell
    pixels: list[tuple[int, int, int, int]] = [(0, 0, 0, 0)] * (w * h)

    def paint_cell(frame: int, gx: int, gy: int, r: int, g: int, b: int, a: int) -> None:
        fc = frame % cols
        fr = frame // cols
        x0 = fc * cell + gx * px_sz
        y0 = fr * cell + gy * px_sz
        for py in range(y0, y0 + px_sz):
            for px in range(x0, x0 + px_sz):
                pixels[py * w + px] = (clamp_byte(r), clamp_byte(g), clamp_byte(b), clamp_byte(a))

    for f in range(16):
        bounce_y = 1 if (f % 4 == 2) else 0
        # Sweep scanner eye x from 4..11 and back
        sweep = f if f < 8 else (15 - f)
        eye_x = 4 + sweep
        ant_on = (f % 2 == 0)
        mouth_lvl = [1, 2, 3, 2, 1, 3, 2, 1][f % 8]

        # Antenna stalk & blinking beacon
        paint_cell(f, 7, 1 + bounce_y, 200, 220, 210, 255)
        paint_cell(f, 8, 1 + bounce_y, 200, 220, 210, 255)
        if ant_on:
            paint_cell(f, 7, 0 + bounce_y, 255, 255, 160, 255)
            paint_cell(f, 8, 0 + bounce_y, 255, 255, 160, 255)
            paint_cell(f, 6, 0 + bounce_y, 180, 255, 180, 120)
            paint_cell(f, 9, 0 + bounce_y, 180, 255, 180, 120)

        # Ears / side bolts
        for ey in (5, 6, 7, 8):
            paint_cell(f, 1, ey + bounce_y, 180, 210, 200, 255)
            paint_cell(f, 14, ey + bounce_y, 180, 210, 200, 255)

        # CRT Chassis head (x=2..13, y=2..13)
        for gy in range(2, 14):
            y = gy + bounce_y
            if y >= grid:
                continue
            for gx in range(2, 14):
                is_border = gx in (2, 13) or gy in (2, 13)
                is_visor = (5 <= gy <= 7) and (4 <= gx <= 11)
                is_mouth = (10 <= gy <= 11) and (4 <= gx <= 11)

                if is_border:
                    paint_cell(f, gx, y, 220, 255, 230, 255)
                elif is_visor:
                    dist = abs(gx - eye_x)
                    if dist == 0:
                        paint_cell(f, gx, y, 255, 255, 255, 255)
                    elif dist == 1:
                        paint_cell(f, gx, y, 160, 255, 180, 240)
                    else:
                        paint_cell(f, gx, y, 30, 75, 45, 220)
                elif is_mouth:
                    # Equalizer bars
                    bar_on = ((gx % 2 == 0) and (gy == 11 or mouth_lvl >= 2)) or (mouth_lvl == 3 and (gx in (6, 7, 8, 9)))
                    if bar_on:
                        paint_cell(f, gx, y, 240, 255, 240, 255)
                    else:
                        paint_cell(f, gx, y, 25, 65, 35, 210)
                else:
                    # Subtle scanline face fill
                    shade = 105 if (gy % 2 == 0) else 85
                    paint_cell(f, gx, y, shade, shade + 35, shade + 10, 235)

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


def pulse(phase: float, duty: float = 0.5) -> float:
    frac = (phase / (2.0 * math.pi)) % 1.0
    return 0.85 if frac < duty else -0.85


def bitcrush(val: float, levels: int = 8) -> float:
    return round(val * levels) / levels


def det_noise(t: float, rate: float = 12000.0) -> float:
    """Deterministic white noise stepped at rate Hz (no RNG state needed)."""
    idx = int(t * rate)
    x = math.sin(idx * 12.9898 + 78.233) * 43758.5453
    return (x - math.floor(x)) * 2.0 - 1.0


def generate_all() -> None:
    print("Generating TGA textures...")
    make_icon_tga(TEXTURES_DIR / "Icon.tga")
    make_spark_tga(TEXTURES_DIR / "spark.tga")
    make_streak_star_tga(TEXTURES_DIR / "streak-star.tga")
    make_chip_tga(TEXTURES_DIR / "chip.tga")
    make_robot_overclock_tga(TEXTURES_DIR / "robot-overclock.tga")

    tau = 2.0 * math.pi

    def arp(t: float, notes: list[float], step: float, decay: float, sq: bool = False) -> float:
        idx = min(len(notes) - 1, int(t / step))
        lt = t - idx * step
        f = notes[idx]
        w = square_ish(tau * f * t) if sq else (math.sin(tau * f * t) + 0.35 * math.sin(2.0 * tau * f * t))
        return 0.55 * env_attack_decay(lt, 0.006, decay) * w

    def robot_chirps(t: float, freqs: list[float], step: float, mod_hz: float, decay: float = 9.0) -> float:
        idx = min(len(freqs) - 1, int(t / step))
        lt = t - idx * step
        f = freqs[idx] + 90.0 * math.sin(tau * 18.0 * lt)
        carrier = pulse(tau * f * t, 0.35)
        ring = 0.65 + 0.35 * math.sin(tau * mod_hz * t)
        return 0.55 * env_attack_decay(lt, 0.003, decay) * bitcrush(carrier * ring, 10)

    def fsk_modem(t: float, baud: float, f0: float, f1: float, noise_mix: float = 0.22) -> float:
        bit_idx = int(t * baud)
        bit = ((bit_idx * 1103515245 + 12345) >> 16) & 1
        f = f1 if bit else f0
        tone = math.sin(tau * f * t)
        return bitcrush((1.0 - noise_mix) * tone + noise_mix * det_noise(t, 8000.0), 12)

    def robot_loop(t: float, bass_notes: list[float], lead_notes: list[float], duty: float) -> float:
        # 120 BPM -> 0.125s per 16th-note step; 4.0s loop = 32 steps (2 bars)
        step_dur = 0.125
        step = int(t / step_dur) % 32
        lt = t - int(t / step_dur) * step_dur
        bf = bass_notes[step % len(bass_notes)]
        lf = lead_notes[step % len(lead_notes)]
        bass = pulse(tau * bf * t, 0.25) * env_attack_decay(lt, 0.003, 9.0) * 0.42
        lead = pulse(tau * lf * t, duty) * env_attack_decay(lt, 0.004, 7.0) * 0.32
        # Kick on beats (step % 4 == 0) + crisp hi-hat on offbeats (step % 2 == 1)
        kick = (math.sin(tau * (135.0 * math.exp(-lt * 22.0) + 42.0) * lt) * math.exp(-lt * 24.0) * 0.55) if (step % 4 == 0) else 0.0
        hat = (det_noise(t, 16000.0) * math.exp(-lt * 45.0) * 0.18) if (step % 2 == 1) else 0.0
        fade = min(1.0, t / 0.03) * min(1.0, (4.0 - t) / 0.03)
        return fade * bitcrush(bass + lead + kick + hat, 14)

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

        # Robot / 80s Computer pack
        ("robot/crit/robot_beep_boop.ogg",
         lambda t: robot_chirps(t, [680, 960, 540, 1240], 0.085, 95.0, 10.0),
         0.36),
        ("robot/crit/cpu_overclock.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.004, 5.5) * bitcrush(pulse(tau * (330 + 1450 * t) * t, 0.25) * (0.7 + 0.3 * math.sin(tau * 120 * t)), 10),
         0.38),
        ("robot/crit/stack_overflow.ogg",
         lambda t: robot_chirps(t, [440, 587.33, 880, 1174.66, 1760], 0.068, 140.0, 11.0),
         0.38),
        ("robot/crit/sudo_crit.ogg",
         lambda t: arp(t, [523.25, 783.99, 1046.5, 1567.98], 0.075, 8.0, sq=True) * (0.75 + 0.25 * math.sin(tau * 85 * t)),
         0.40),
        ("robot/crit/divide_by_zero.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.003, 6.5) * bitcrush(pulse(tau * (1320 - 650 * t + 140 * math.sin(tau * 28 * t)) * t, 0.5), 8),
         0.38),
        ("robot/crit/dialup_blast.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.006, 4.5) * fsk_modem(t, 38.0, 1200.0, 2250.0, 0.24),
         0.44),
        ("robot/crit/floppy_seek.ogg",
         lambda t: 0.65 * env_attack_decay(t % 0.065, 0.001, 32.0) * env_attack_decay(t, 0.002, 3.0) * bitcrush(pulse(tau * (160 + 90 * (int(t / 0.065) % 3)) * t, 0.3) + 0.35 * det_noise(t, 4000.0), 8),
         0.39),

        ("robot/small/bit_flip_01.ogg",
         lambda t: robot_chirps(t, [880, 1320], 0.06, 110.0, 16.0),
         0.14),
        ("robot/small/bit_flip_02.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.002, 18.0) * bitcrush(pulse(tau * 1046.5 * t, 0.25), 8),
         0.15),
        ("robot/small/ack_click_03.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.001, 24.0) * bitcrush(pulse(tau * 1480 * t, 0.5) + 0.3 * det_noise(t, 6000.0), 6),
         0.12),
        ("robot/small/ping_blip_04.ogg",
         lambda t: 0.5 * env_attack_decay(t, 0.002, 16.0) * math.sin(tau * (980 + 420 * t) * t) * (0.75 + 0.25 * math.sin(tau * 180 * t)),
         0.16),

        ("robot/hurt/kernel_panic.ogg",
         lambda t: 0.58 * env_attack_decay(t, 0.003, 5.5) * bitcrush(pulse(tau * (150 + 45 * (1 if int(t * 18) % 2 == 0 else -1)) * t, 0.5) * (0.65 + 0.35 * math.sin(tau * 55 * t)), 8),
         0.44),
        ("robot/hurt/syntax_error.ogg",
         lambda t: robot_chirps(t, [440, 293.66, 196.0], 0.12, 65.0, 9.0),
         0.40),
        ("robot/hurt/low_battery.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.005, 4.0) * bitcrush(pulse(tau * (520 * math.exp(-t * 2.2)) * t, 0.35), 8),
         0.48),
        ("robot/hurt/segfault_glitch.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.002, 6.0) * bitcrush(pulse(tau * (220 + 600 * (((int(t * 26) * 7) % 5) / 5.0)) * t, 0.5) + 0.25 * det_noise(t, 5000.0), 6),
         0.42),
        ("robot/hurt/modem_err_404.ogg",
         lambda t: 0.52 * env_attack_decay(t, 0.005, 4.5) * fsk_modem(t, 22.0, 480.0, 940.0, 0.38),
         0.46),

        ("robot/kill/rm_rf_kill.ogg",
         lambda t: 0.52 * env_attack_decay(t, 0.004, 3.8) * (arp(t, [659.25, 523.25, 783.99, 1046.5], 0.10, 7.0, sq=True) + 0.25 * pulse(tau * 130.81 * t, 0.25)),
         0.68),
        ("robot/kill/process_killed.ogg",
         lambda t: robot_chirps(t, [880, 783.99, 1046.5, 1318.51], 0.11, 120.0, 6.5),
         0.58),
        ("robot/kill/ctrl_alt_del.ogg",
         lambda t: arp(t, [523.25, 659.25, 1046.5], 0.13, 4.5, sq=True) * (0.8 + 0.2 * math.sin(tau * 90 * t)),
         0.62),
        ("robot/kill/shutdown_win.ogg",
         lambda t: arp(t, [1046.5, 783.99, 659.25, 523.25], 0.14, 4.0, sq=False) * 0.9 + 0.15 * pulse(tau * 261.63 * t, 0.25) * env_attack_decay(t, 0.01, 3.5),
         0.72),

        ("robot/dodge/firewall_block.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.002, 10.0) * bitcrush(pulse(tau * 987.77 * t, 0.5) * (0.65 + 0.35 * math.sin(tau * 170 * t)), 8),
         0.28),
        ("robot/dodge/access_denied.ogg",
         lambda t: robot_chirps(t, [587.33, 440.0], 0.11, 75.0, 10.0),
         0.26),
        ("robot/dodge/packet_dropped.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.003, 12.0) * bitcrush(pulse(tau * (980 - 620 * t) * t, 0.25), 8),
         0.24),
        ("robot/dodge/not_found_404.ogg",
         lambda t: robot_chirps(t, [740, 1110, 880], 0.075, 115.0, 12.0),
         0.25),

        ("robot/death/bsod_crash.ogg",
         lambda t: 0.55 * env_attack_decay(t, 0.005, 2.2) * bitcrush(
             (pulse(tau * (320 - 190 * min(1.0, t / 0.5)) * t, 0.5) if t < 0.55 else pulse(tau * (110 + 18 * (int(t * 20) % 2)) * t, 0.5)) * (0.7 + 0.3 * math.sin(tau * 45 * t)),
             7
         ),
         1.05),
        ("robot/death/power_off_down.ogg",
         lambda t: 0.58 * env_attack_decay(t, 0.008, 2.4) * bitcrush(pulse(tau * max(40.0, 440.0 * math.exp(-t * 2.8)) * t, 0.35), 9),
         1.00),

        ("robot/milestone/boot_fanfare.ogg",
         lambda t: arp(t, [523.25, 659.25, 783.99, 1046.5, 1318.51], 0.13, 3.8, sq=True) * (0.82 + 0.18 * math.sin(tau * 105 * t)),
         0.92),
        ("robot/milestone/upgrade_complete.ogg",
         lambda t: robot_chirps(t, [587.33, 739.99, 880.0, 1174.66, 1479.98], 0.13, 125.0, 5.0),
         0.88),

        ("robot/streak/robot_overdrive_loop.ogg",
         lambda t: robot_loop(
             t,
             [110.0, 110.0, 164.81, 110.0, 130.81, 130.81, 196.0, 146.83],
             [440.0, 523.25, 659.25, 523.25, 440.0, 659.25, 880.0, 659.25,
              392.0, 493.88, 587.33, 493.88, 523.25, 659.25, 783.99, 880.0],
             0.30,
         ),
         4.00),
        ("robot/streak/mainframe_turbo_loop.ogg",
         lambda t: robot_loop(
             t,
             [130.81, 130.81, 196.0, 130.81, 146.83, 146.83, 220.0, 164.81],
             [523.25, 659.25, 783.99, 1046.5, 783.99, 659.25, 523.25, 659.25,
              587.33, 739.99, 880.0, 1174.66, 880.0, 739.99, 587.33, 783.99],
             0.50,
         ),
         4.00),
    ]

    print(f"Generating {len(clips)} placeholder .ogg clips via ffmpeg...")
    for rel, fn, dur in clips:
        synth_ogg(SOUNDS_DIR / rel, fn, dur)

    print("Sample assets generated successfully.")


if __name__ == "__main__":
    generate_all()
