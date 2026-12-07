using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;

static class Sha256Tests
{
    const int ContextSize = 104;
    const int DigestSize = 32;
    static int hashChecks;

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
        ++hashChecks;
    }

    static Dictionary<string, string> CheckVectors(string path)
    {
        var digests = new Dictionary<string, string>();
        foreach (string line in File.ReadLines(path))
        {
            string entry = line.Trim();
            if (entry.Length == 0 || entry.StartsWith("#", StringComparison.Ordinal))
                continue;

            var fields = entry.Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
            Check(fields.Length == 3 && fields[2].Length == DigestSize * 2, "Invalid vector entry");
            string inputHex = fields[1] == "-" ? "" : fields[1];
            Check(inputHex.Length % 2 == 0, "Invalid input hex in vector " + fields[0]);
            var input = new byte[inputHex.Length / 2];
            for (int i = 0; i < input.Length; ++i)
                input[i] = Convert.ToByte(inputHex.Substring(i * 2, 2), 16);

            foreach (int chunk in new[] { int.MaxValue, 64, 65, 1 })
                CheckHash(input, fields[2], chunk);
            digests.Add(fields[0], fields[2]);
        }
        return digests;
    }

    static void CheckAbi(Dictionary<string, string> digests)
    {
        var context = new byte[ContextSize];
        var digest = new byte[DigestSize];
        Check(ProbeAbi(context, 0, digest) == 0, "Init ABI check failed");
        Check(ProbeAbi(context, 3, digest) == 0, "Rejected Update ABI check failed");
        Check(ProbeAbi(context, 1, digest) == 0, "Buffered Update ABI check failed");
        Check(ProbeAbi(context, 2, digest) == 0, "Final ABI check failed");
        Check(Hex(digest) == digests["abc"], "ABI probe hashed abc incorrectly");

        Check(ProbeAbi(context, 0, digest) == 0, "Reinitialization ABI check failed");
        Check(ProbeAbi(context, 4, digest) == 0, "Full-block Update ABI check failed");
        Check(ProbeAbi(context, 2, digest) == 0, "Full-block Final ABI check failed");
        Check(Hex(digest) == digests["full-block"], "ABI probe hashed a full block incorrectly");
    }

    static void CheckArguments(string emptyDigest)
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
        Check(Hex(digest) == emptyDigest, "A rejected call changed the hash");
        Check(Sha256Update(context, IntPtr.Zero, 0) == 1, "Update accepted a finalized context");
        Check(Sha256Final(context, digest) == 1, "Final accepted a finalized context");
        Check(Sha256Init(context) == 0, "Init failed on a finalized context");
        Check(Sha256Final(context, digest) == 0 && Hex(digest) == emptyDigest, "Reinitialization failed");
    }

    static int Main(string[] args)
    {
        try
        {
            Check(args.Length == 1, "Pass the path to the shared SHA-256 vectors");
            var digests = CheckVectors(args[0]);
            CheckArguments(digests["empty"]);
            CheckAbi(digests);

            var random = new Random(12);
            using (var reference = SHA256.Create())
            {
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

            Console.WriteLine("Passed " + hashChecks +
                " hash checks, argument checks, and the Windows x64 ABI checks.");
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }
}
