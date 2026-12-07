import argparse
import ctypes as C
import hashlib
from pathlib import Path
import random
import re
import subprocess


class Context(C.Structure):
    _fields_ = [
        ("state", C.c_uint32 * 8),
        ("total_bytes", C.c_uint64),
        ("tail", C.c_uint8 * 64),
    ]


Digest = C.c_uint8 * 32


def check(ok, message):
    if not ok:
        raise AssertionError(message)


def check_vectors(library, path):
    digests = {}
    for line in path.read_text(encoding="ascii").splitlines():
        entry = line.strip()
        if not entry or entry.startswith("#"):
            continue
        name, message, expected = entry.split()
        check(len(expected) == 64, f"invalid digest in vector {name}")
        check(name not in digests, f"duplicate vector {name}")
        data = b"" if message == "-" else bytes.fromhex(message)
        for chunk in (8192, 64, 65, 1):
            library.check_hash(data, expected, chunk)
        digests[name] = expected
    return digests


def verify_elf(directory, objdump, readelf, sha_ni):
    path = directory / "libsha256.so"
    dynamic = subprocess.check_output([readelf, "-d", path], text=True)
    symbols = subprocess.check_output([readelf, "--dyn-syms", "--wide", path], text=True)
    instructions = subprocess.check_output(
        [objdump, "-d", "-M", "intel", "--no-show-raw-insn", path], text=True
    )
    code = [line.split(":", 1)[1] for line in instructions.splitlines()
            if re.match(r"^\s*[0-9a-f]+:", line)]
    check(bool(code), "no ELF instructions found")
    check("(NEEDED)" not in dynamic and "(TEXTREL)" not in dynamic,
          "unexpected dynamic dependency or text relocation")
    exports = {
        row[-1] for row in map(str.split, symbols.splitlines())
        if len(row) >= 8 and row[0][:-1].isdigit() and row[6] != "UND"
    }
    check(exports == {"Sha256Init", "Sha256Update", "Sha256Final"},
          f"unexpected ELF exports: {exports}")
    check(not any(re.search(r"\b(?:rsp|esp|push\w*|pop\w*|enter|leave|call\w*)\b", line)
                  for line in code), "unexpected stack access in library code")
    sha_code = any(re.search(r"\bsha256rnds2\b", line) for line in code)
    check(sha_code == sha_ni, "ELF code does not match the selected CPU variant")


class Library:
    def __init__(self, directory):
        self.hash_checks = 0
        self.api = C.CDLL(str(directory / "libsha256.so"))
        self.abi = C.CDLL(str(directory / "libsha256-abi.so"))
        self.api.Sha256Init.argtypes = [C.POINTER(Context)]
        self.api.Sha256Update.argtypes = [C.POINTER(Context), C.c_void_p, C.c_uint64]
        self.api.Sha256Final.argtypes = [C.POINTER(Context), C.POINTER(C.c_uint8)]
        self.abi.ProbeAbi.argtypes = [C.POINTER(Context), C.c_int, C.POINTER(C.c_uint8)]

    def check_hash(self, data, expected, segment_size):
        context = Context()
        digest = Digest()
        input_buffer = (C.c_uint8 * len(data)).from_buffer_copy(data)
        check(self.api.Sha256Init(context) == 0, "init failed")
        for offset in range(0, len(data), segment_size):
            check(self.api.Sha256Update(
                context, C.byref(input_buffer, offset), min(segment_size, len(data) - offset)
            ) == 0, f"update failed at {offset}")
        check(self.api.Sha256Final(context, digest) == 0, "final failed")
        check(bytes(digest).hex() == expected,
              f"digest mismatch for {len(data)} bytes in chunks of {segment_size}")
        self.hash_checks += 1

    def check_abi(self, digests):
        context = Context()
        digest = Digest()
        for mode in (0, 3, 1, 2):
            check(self.abi.ProbeAbi(context, mode, digest) == 0, f"ABI check {mode} failed")
        check(bytes(digest).hex() == digests["abc"], "ABI probe hashed abc incorrectly")
        for mode in (0, 4, 2):
            check(self.abi.ProbeAbi(context, mode, digest) == 0, f"ABI check {mode} failed")
        check(bytes(digest).hex() == digests["full-block"],
              "ABI probe hashed a full block incorrectly")

    def check_arguments(self, empty_digest):
        context = Context()
        digest = Digest()
        check(self.api.Sha256Init(None) == 1, "init accepted a null context")
        check(self.api.Sha256Update(None, None, 0) == 1, "update accepted a null context")
        check(self.api.Sha256Final(None, digest) == 1, "final accepted a null context")
        check(self.api.Sha256Init(context) == 0, "init failed")
        check(self.api.Sha256Update(context, None, 0) == 0, "empty update failed")
        check(self.api.Sha256Update(context, None, 1) == 1, "update accepted null input")
        check(self.api.Sha256Update(context, 1, 1 << 61) == 1, "update accepted oversized input")
        check(self.api.Sha256Final(context, None) == 1, "final accepted null output")
        check(self.api.Sha256Final(context, digest) == 0 and bytes(digest).hex() == empty_digest,
              "rejected call changed the hash")
        check(self.api.Sha256Update(context, None, 0) == 1, "update accepted a finalized context")
        check(self.api.Sha256Final(context, digest) == 1, "final accepted a finalized context")
        check(self.api.Sha256Init(context) == 0, "reinitialization failed")
        check(self.api.Sha256Final(context, digest) == 0 and bytes(digest).hex() == empty_digest,
              "reinitialized context produced a wrong digest")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("vectors", type=Path)
    parser.add_argument("--objdump", required=True)
    parser.add_argument("--readelf", required=True)
    parser.add_argument("--sha-ni", action="store_true")
    args = parser.parse_args()
    directory = args.directory.resolve()
    check(C.sizeof(Context) == 104 and Context.tail.offset == 40
          and Context.total_bytes.offset == 32, "unexpected public context layout")
    verify_elf(directory, args.objdump, args.readelf, args.sha_ni)
    library = Library(directory)
    digests = check_vectors(library, args.vectors)
    library.check_arguments(digests["empty"])
    library.check_abi(digests)
    rng = random.Random(12)
    for size in range(256):
        data = rng.randbytes(size)
        digest = hashlib.sha256(data).hexdigest()
        for chunk in (8192, 64, 65, 1):
            library.check_hash(data, digest, chunk)
    for _ in range(128):
        data = rng.randbytes(rng.randrange(8192))
        digest = hashlib.sha256(data).hexdigest()
        library.check_hash(data, digest, 8192)
        library.check_hash(data, digest, rng.randrange(1, 512))
    print(f"Passed {library.hash_checks} hash checks, argument checks, System V ABI and ELF checks.")


if __name__ == "__main__":
    main()
