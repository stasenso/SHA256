using System;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

static class Sha256Tests
{
    const int ContextSize = 104;
    const int DigestSize = 32;
    const string EmptyDigest = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    const string AbcDigest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    [DllImport("sha-256.dll", ExactSpelling = true)]
    static extern int Sha256Init([In, Out] byte[] context);

    [DllImport("sha-256.dll", ExactSpelling = true)]
    static extern int Sha256Update([In, Out] byte[] context, IntPtr data, ulong size);

    [DllImport("sha-256.dll", ExactSpelling = true)]
    static extern int Sha256Final([In, Out] byte[] context, [Out] byte[] digest);

    [DllImport("sha-256.dll", ExactSpelling = true)]
    static extern int ProbeAbi([In, Out] byte[] context, int mode, [Out] byte[] digest);

    static string Hex(byte[] bytes)
    {
        return BitConverter.ToString(bytes).Replace("-", "").ToLowerInvariant();
    }

    static void Check(bool success, string message)
    {
        if (!success)
            throw new InvalidOperationException(message);
    }

    static void CheckHash(byte[] input, string expected, int segmentSize)
    {
        var context = new byte[ContextSize];
        var digest = new byte[DigestSize];
        Check(Sha256Init(context) == 0, "Init failed");

        var pinned = GCHandle.Alloc(input, GCHandleType.Pinned);
        try
        {
            for (int offset = 0; offset < input.Length;)
            {
                int size = Math.Min(segmentSize, input.Length - offset);
                var address = IntPtr.Add(pinned.AddrOfPinnedObject(), offset);
                Check(Sha256Update(context, address, (ulong)size) == 0, "Update failed at byte " + offset);
                offset += size;
            }
        }
        finally
        {
            pinned.Free();
        }

        Check(Sha256Final(context, digest) == 0, "Final failed");
        string actual = Hex(digest);
        Check(actual == expected, "Hash mismatch for length " + input.Length +
            " and segment size " + segmentSize + ". Expected " + expected + ", got " + actual);
    }

    static void CheckAbi(SHA256 reference)
    {
        var context = new byte[ContextSize];
        var digest = new byte[DigestSize];
        Check(ProbeAbi(context, 0, digest) == 0, "Init ABI check failed");
        Check(ProbeAbi(context, 3, digest) == 0, "Rejected Update ABI check failed");
        Check(ProbeAbi(context, 1, digest) == 0, "Buffered Update ABI check failed");
        Check(ProbeAbi(context, 2, digest) == 0, "Final ABI check failed");
        Check(Hex(digest) == AbcDigest, "ABI probe hashed abc incorrectly");

        Check(ProbeAbi(context, 0, digest) == 0, "Reinitialization ABI check failed");
        Check(ProbeAbi(context, 4, digest) == 0, "Full-block Update ABI check failed");
        Check(ProbeAbi(context, 2, digest) == 0, "Full-block Final ABI check failed");
        var input = Encoding.ASCII.GetBytes(new string('a', 64));
        Check(Hex(digest) == Hex(reference.ComputeHash(input)), "ABI probe hashed a full block incorrectly");
    }

    static void CheckArguments()
    {
        var context = new byte[ContextSize];
        var digest = new byte[DigestSize];
        Check(Sha256Init(null) == 1, "Init accepted a null context");
        Check(Sha256Update(null, IntPtr.Zero, 0) == 1, "Update accepted a null context");
        Check(Sha256Final(null, digest) == 1, "Final accepted a null context");
        Check(Sha256Init(context) == 0, "Init failed");
        Check(Sha256Update(context, IntPtr.Zero, 0) == 0, "Empty Update failed");
        Check(Sha256Update(context, IntPtr.Zero, 1) == 1, "Update accepted null data with nonzero length");
        Check(Sha256Update(context, new IntPtr(1), 1UL << 61) == 1, "Update accepted an oversized message");
        Check(Sha256Final(context, null) == 1, "Final accepted a null digest");
        Check(Sha256Final(context, digest) == 0, "Final failed after a rejected call");
        Check(Hex(digest) == EmptyDigest, "A rejected call changed the hash");
        Check(Sha256Update(context, IntPtr.Zero, 0) == 1, "Update accepted a finalized context");
        Check(Sha256Final(context, digest) == 1, "Final accepted a finalized context");
        Check(Sha256Init(context) == 0, "Init failed on a finalized context");
        Check(Sha256Final(context, digest) == 0 && Hex(digest) == EmptyDigest, "Reinitialization failed");
    }

    static int Main()
    {
        try
        {
            CheckArguments();
            CheckHash(new byte[0], EmptyDigest, int.MaxValue);
            CheckHash(Encoding.ASCII.GetBytes("abc"), AbcDigest, 2);

            var random = new Random(12);
            using (var reference = SHA256.Create())
            {
                CheckAbi(reference);
                for (int length = 0; length < 256; ++length)
                {
                    var input = new byte[length];
                    random.NextBytes(input);
                    string expected = Hex(reference.ComputeHash(input));
                    CheckHash(input, expected, int.MaxValue);
                    CheckHash(input, expected, 64);
                    CheckHash(input, expected, 65);
                    CheckHash(input, expected, 1);
                }

                for (int i = 0; i < 128; ++i)
                {
                    var input = new byte[random.Next(8192)];
                    random.NextBytes(input);
                    string expected = Hex(reference.ComputeHash(input));
                    CheckHash(input, expected, int.MaxValue);
                    CheckHash(input, expected, random.Next(1, 512));
                }
            }

            Console.WriteLine("Passed 1282 hash checks, argument checks, and the Windows x64 ABI checks.");
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }
}
