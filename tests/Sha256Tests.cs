using System;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

static class Sha256Tests
{
    const string EmptyDigest = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    const string AbcDigest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    [DllImport("sha-256.dll", ExactSpelling = true)]
    static extern int Sha256(IntPtr data, ulong total, ulong size, [In, Out] uint[] digest, ulong last);

    [DllImport("sha-256.dll", ExactSpelling = true)]
    static extern int ProbeAbi([In, Out] uint[] digest, int mode);

    static string Hex(uint[] digest)
    {
        return string.Concat(Array.ConvertAll(digest, word => word.ToString("x8")));
    }

    static void Check(bool success, string message)
    {
        if (!success)
            throw new InvalidOperationException(message);
    }

    static void CheckHash(byte[] input, string expected, int segment, bool finalizeEmpty = false)
    {
        var digest = new uint[8];
        var pinned = GCHandle.Alloc(input, GCHandleType.Pinned);
        try
        {
            int offset = 0;
            while (input.Length - offset > segment ||
                   (finalizeEmpty && input.Length - offset == segment))
            {
                var address = IntPtr.Add(pinned.AddrOfPinnedObject(), offset);
                Check(Sha256(address, (ulong)input.Length, (ulong)segment, digest, 0) == 0,
                    "Update failed at byte " + offset);
                offset += segment;
            }

            var tail = input.Length == offset ? IntPtr.Zero : IntPtr.Add(pinned.AddrOfPinnedObject(), offset);
            Check(Sha256(tail, (ulong)input.Length, (ulong)(input.Length - offset), digest, 1) == 0,
                "Final failed at byte " + offset);
        }
        finally
        {
            pinned.Free();
        }

        string actual = Hex(digest);
        Check(actual == expected, "Hash mismatch for length " + input.Length +
            " and segment size " + segment + ". Expected " + expected + ", got " + actual);
    }

    static string ReferenceHash(SHA256 reference, byte[] input)
    {
        return BitConverter.ToString(reference.ComputeHash(input)).Replace("-", "").ToLowerInvariant();
    }

    static void CheckAbi()
    {
        var initialized = new uint[8];
        int result = ProbeAbi(initialized, 0);
        Check(result == 0, "Sha256Init ABI check failed, code " + result);
        Check(Hex(initialized) == "6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19",
            "Incorrect initial state");

        result = ProbeAbi(initialized, 1);
        Check(result == 0, "Sha256 success ABI check failed, code " + result);
        Check(Hex(initialized) == AbcDigest, "ABI probe hashed abc incorrectly");

        result = ProbeAbi(initialized, 2);
        Check(result == 0, "Sha256 error ABI check failed, code " + result);
        Check(Hex(initialized) == AbcDigest, "A rejected call changed the digest");
        Check(Sha256(IntPtr.Zero, 3, 3, initialized, 1) == 1, "Null input with nonzero length was accepted");
        Check(Sha256(IntPtr.Zero, 0, 0, null, 1) == 1, "Null digest was accepted");
    }

    static int Main()
    {
        try
        {
            CheckAbi();
            CheckHash(new byte[0], EmptyDigest, int.MaxValue);
            CheckHash(Encoding.ASCII.GetBytes("abc"), AbcDigest, int.MaxValue);

            var random = new Random(12);
            using (var reference = SHA256.Create())
            {
                for (int length = 0; length < 256; ++length)
                {
                    var input = new byte[length];
                    random.NextBytes(input);
                    string expected = ReferenceHash(reference, input);
                    CheckHash(input, expected, int.MaxValue);
                    CheckHash(input, expected, 64, finalizeEmpty: true);
                }

                for (int i = 0; i < 128; ++i)
                {
                    var input = new byte[random.Next(8192)];
                    random.NextBytes(input);
                    string expected = ReferenceHash(reference, input);
                    CheckHash(input, expected, int.MaxValue);
                    CheckHash(input, expected, random.Next(1, 64) * 64);
                }
            }

            Console.WriteLine("Passed 770 hash checks and the Windows x64 ABI checks.");
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }
}
