#!/usr/bin/env python3
"""
Hardware Optimization Modeling:
  1. 1-Round-Per-Cycle Permutation:
     - Baseline executes 2 Keccak-f[1600] rounds/cycle (12 cycles/permutation).
     - Optimized RTL executes 1 round/cycle (24 cycles/permutation), halving
       combinational round logic area and shortening the critical path (higher Fmax).
  2. Bufferless Absorption:
     - Baseline buffers 576 bits (9 x 64-bit words) in padder.v before XORing into state.
     - Optimized RTL absorbs 64-bit words directly into the state register without a
       576-bit input buffer, eliminating buffer flip-flop area. For single-block small
       packets (<= 71 bytes), no inter-block stall occurs during absorption; for multi-block
       packets (>= 72 bytes), the sender stalls while the 24-cycle permutation executes.
"""

import os
import random

# ============================================================================
# Configuration (match these to your rtl/padder1.v and sw/gen_vectors.py)
# ============================================================================
DOMAIN_SEP   = 0x01   # 0x01 = Original Keccak-512 (OpenCores default); 0x06 = NIST SHA3-512
WORD_ENDIAN  = "big"  # Byte order on 64-bit DUT `in` bus ("big" for OpenCores keccak.v)
RATE_BYTES   = 72     # 576-bit rate for Keccak-512 / SHA3-512
OUT_HEX_PATH = os.path.join(os.path.dirname(__file__), "..", "sim", "small_packet_vectors.hex")

# Timing model constants (update with your synthesized Fmax from syn/runs/)
OPT_CLK_NS   = 1.6    # Optimized 1-round/cycle target period (e.g., syn/runs/1.6ns)
BASE_CLK_NS  = 2.5    # Baseline 2-round/cycle period for comparison

MASK64 = (1 << 64) - 1
RC = [
    0x0000000000000001, 0x0000000000008082, 0x800000000000808A, 0x8000000080008000,
    0x000000000000808B, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
    0x000000000000008A, 0x0000000000000088, 0x0000000080008009, 0x000000008000000A,
    0x000000008000808B, 0x800000000000008B, 0x8000000000008089, 0x8000000000008003,
    0x8000000000008002, 0x8000000000000080, 0x000000000000800A, 0x800000008000000A,
    0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
]


def rotl64(x, n):
    return ((x << n) | (x >> (64 - n))) & MASK64


def keccak_f1600(state):
    """Exact 24-round Keccak-f[1600] permutation (mirrors 1-round/cycle FSM)."""
    A = [[state[x + 5 * y] for y in range(5)] for x in range(5)]
    for r in range(24):
        # Theta
        C = [A[x][0] ^ A[x][1] ^ A[x][2] ^ A[x][3] ^ A[x][4] for x in range(5)]
        D = [C[(x - 1) % 5] ^ rotl64(C[(x + 1) % 5], 1) for x in range(5)]
        for x in range(5):
            for y in range(5):
                A[x][y] ^= D[x]
        # Rho & Pi
        B = [[0] * 5 for _ in range(5)]
        B[0][0] = A[0][0]
        x, y = 1, 0
        for t in range(24):
            offset = ((t + 1) * (t + 2) // 2) % 64
            nx, ny = y, (2 * x + 3 * y) % 5
            B[nx][ny] = rotl64(A[x][y], offset)
            x, y = nx, ny
        # Chi
        for x in range(5):
            for y in range(5):
                A[x][y] = B[x][y] ^ ((~B[(x + 1) % 5][y] & MASK64) & B[(x + 2) % 5][y])
        # Iota
        A[0][0] ^= RC[r]
    return [A[x][y] for y in range(5) for x in range(5)]


def keccak512_golden(msg: bytes, domain_sep: int = DOMAIN_SEP) -> bytes:
    """Bit-exact Keccak-512 / SHA3-512 golden hash."""
    # pad10*1 to multiple of RATE_BYTES (72 bytes)
    padded = bytearray(msg)
    padded.append(domain_sep)
    while len(padded) % RATE_BYTES != 0:
        padded.append(0x00)
    padded[-1] |= 0x80

    state = [0] * 25
    for off in range(0, len(padded), RATE_BYTES):
        block = padded[off : off + RATE_BYTES]
        for i in range(RATE_BYTES // 8):
            lane = int.from_bytes(block[8 * i : 8 * i + 8], "little")
            state[i] ^= lane
        state = keccak_f1600(state)

    # Squeeze 512 bits (8 x 64-bit lanes)
    out = b"".join(state[i].to_bytes(8, "little") for i in range(8))
    return out


def pack_input_words(msg: bytes):
    """
    Split message into 64-bit bus beats for the DUT:
    Returns list of (word64, is_last, byte_num).
    Note: OpenCores keccak expects a final beat with is_last=1 and byte_num in 0..7.
    """
    beats = []
    n = len(msg)
    full_words = n // 8
    rem = n % 8

    for i in range(full_words):
        chunk = msg[8 * i : 8 * i + 8]
        w = int.from_bytes(chunk, WORD_ENDIAN)
        beats.append((w, 0, 0))

    # Final beat carries 0..7 remaining bytes with is_last=1
    tail = msg[full_words * 8 :]
    if WORD_ENDIAN == "big":
        padded_tail = tail + b"\x00" * (8 - rem)
    else:
        padded_tail = b"\x00" * (8 - rem) + tail
    w_last = int.from_bytes(padded_tail, WORD_ENDIAN)
    beats.append((w_last, 1, rem))
    return beats


def estimate_cycles(msg_len: int):
    """
    Analytical cycle model for small packets:
      - num_blocks: number of 72-byte sponge blocks after pad10*1
      - opt_cycles (1 rnd/cyc, bufferless): (beats_in_block + 24) per block
      - base_cycles (2 rnd/cyc, buffered):  9 fill + 12 perm + overlap on extra blocks
    """
    num_blocks = (msg_len // RATE_BYTES) + 1
    total_beats = (msg_len // 8) + 1
    opt_cycles = total_beats + num_blocks * 24
    base_cycles = 9 + num_blocks * 12 + max(0, (num_blocks - 1) * 0)
    return num_blocks, opt_cycles, base_cycles


def build_testcases():
    rng = random.Random(20260220)  # Deterministic seed for reproducibility
    return [
        ("TC01_empty_0B",          b""),
        ("TC02_single_byte_1B",    b"\xA5"),
        ("TC03_subword_7B",        b"CS220_!"),
        ("TC04_exact_word_8B",     b"01234567"),
        ("TC05_iot_header_16B",    bytes(range(0x10, 0x20))),
        ("TC06_key_block_32B",     bytes(rng.getrandbits(8) for _ in range(32))),
        ("TC07_cacheline_64B",     bytes(rng.getrandbits(8) for _ in range(64))),
        ("TC08_rate_minus1_71B",   bytes(rng.getrandbits(8) for _ in range(71))),
        ("TC09_exact_rate_72B",    bytes(rng.getrandbits(8) for _ in range(72))),
        ("TC10_rate_plus1_73B",    bytes(rng.getrandbits(8) for _ in range(73))),
        ("TC11_all_ones_48B",      b"\xFF" * 48),
        ("TC12_two_block_144B",    bytes(rng.getrandbits(8) for _ in range(144))),
    ]


def main():
    cases = build_testcases()
    os.makedirs(os.path.dirname(OUT_HEX_PATH), exist_ok=True)

    print(f"{'Testcase':<24} {'Bytes':>5} {'Blocks':>6} {'Opt Cyc':>8} {'Opt(ns)':>8} {'Base(ns)':>9}")
    print("-" * 68)

    with open(OUT_HEX_PATH, "w") as f:
        f.write(f"{len(cases)}\n")
        for tc_id, (name, msg) in enumerate(cases):
            digest = keccak512_golden(msg)
            beats = pack_input_words(msg)
            nblk, opt_c, base_c = estimate_cycles(len(msg))
            print(
                f"{name:<24} {len(msg):>5} {nblk:>6} {opt_c:>8} "
                f"{opt_c * OPT_CLK_NS:>8.1f} {base_c * BASE_CLK_NS:>9.1f}"
            )
            # File format per testcase:
            # Header: <tc_id> <num_bytes> <num_beats> <expected_512bit_digest_hex>
            # Followed by <num_beats> lines: <word64_hex> <is_last> <byte_num>
            f.write(f"{tc_id} {len(msg)} {len(beats)} {digest.hex()}\n")
            for w, is_last, bnum in beats:
                f.write(f"{w:016x} {is_last} {bnum}\n")

    print(f"\nWrote {len(cases)} golden small-packet vectors to: {OUT_HEX_PATH}")


if __name__ == "__main__":
    main()