using System;
using System.Linq;
using System.Net;
using System.Text;

namespace WildCards.Agent
{
    // A lobby code is the host's address in a form friends can type:
    //   WC1-XXXX-XXXX-XXXX-XXXXXX
    // Crockford base32 of 11 bytes: version (1), IPv4 (4), gate port (2), the
    // first 3 bytes of SHA-256 of the host's id (so a code can't lead to some
    // other host at a reused address), and a checksum byte (typos fail fast).
    // No server is involved: the code *is* the address. IPv6 and VPN host
    // names don't fit, so the join box also takes a plain "host:port".
    static class LobbyCode
    {
        const string Alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";   // Crockford: no I, L, O, U
        const byte Version = 1;
        const string Prefix = "WC1-";

        public static string Encode(IPAddress address, int port, byte[] hostFingerprint)
        {
            byte[] ip = address.MapToIPv4().GetAddressBytes();
            byte[] data = new byte[11];
            data[0] = Version;
            Array.Copy(ip, 0, data, 1, 4);
            data[5] = (byte)(port >> 8);
            data[6] = (byte)port;
            Array.Copy(hostFingerprint, 0, data, 7, 3);
            data[10] = Checksum(data, 10);
            string text = ToBase32(data);   // 18 characters
            return Prefix + text.Substring(0, 4) + "-" + text.Substring(4, 4) + "-" + text.Substring(8, 4) + "-" + text.Substring(12);
        }

        // A code or a "host:port". fingerprint is null for a plain address.
        public static bool TryDecode(string text, out string host, out int port, out byte[] fingerprint, out string problem)
        {
            host = null;
            port = 0;
            fingerprint = null;
            problem = null;
            text = (text ?? "").Trim();
            if (text.Length == 0)
            {
                problem = "Enter the lobby code your friend gave you.";
                return false;
            }

            string compact = new string(text.ToUpperInvariant().Where(c => c != '-' && c != ' ').ToArray());
            if (compact.StartsWith("WC1"))
            {
                byte[] data = FromBase32(compact.Substring(3));
                if (data == null || data.Length < 11 || data[0] != Version || data[10] != Checksum(data, 10))
                {
                    problem = "That lobby code isn't right. Check it for typos.";
                    return false;
                }
                host = new IPAddress(data.Skip(1).Take(4).ToArray()).ToString();
                port = (data[5] << 8) | data[6];
                fingerprint = data.Skip(7).Take(3).ToArray();
                return true;
            }

            // host:port, [ipv6]:port, or just a host (default gate port).
            int colon = text.LastIndexOf(':');
            bool bracketed = text.StartsWith("[");
            if (colon > 0 && (bracketed ? text.IndexOf(']') < colon : text.IndexOf(':') == colon))
            {
                host = text.Substring(0, colon).Trim('[', ']');
                if (!int.TryParse(text.Substring(colon + 1), out port) || port < 1 || port > 65535)
                {
                    problem = "That address has a bad port number.";
                    return false;
                }
            }
            else
            {
                host = text.Trim('[', ']');
                port = 3725;
            }
            if (host.Length == 0 || host.Any(char.IsWhiteSpace))
            {
                problem = "That lobby code isn't right. Check it for typos.";
                return false;
            }
            return true;
        }

        static byte Checksum(byte[] data, int length)
        {
            int sum = 0x5A;
            for (int i = 0; i < length; i++)
                sum = (sum * 31 + data[i]) & 0xFF;
            return (byte)sum;
        }

        static string ToBase32(byte[] data)
        {
            StringBuilder text = new StringBuilder();
            int buffer = 0, bits = 0;
            foreach (byte b in data)
            {
                buffer = (buffer << 8) | b;
                bits += 8;
                while (bits >= 5)
                {
                    text.Append(Alphabet[(buffer >> (bits - 5)) & 31]);
                    bits -= 5;
                }
            }
            if (bits > 0)
                text.Append(Alphabet[(buffer << (5 - bits)) & 31]);
            return text.ToString();
        }

        static byte[] FromBase32(string text)
        {
            int buffer = 0, bits = 0;
            System.Collections.Generic.List<byte> data = new System.Collections.Generic.List<byte>();
            foreach (char raw in text)
            {
                char c = raw switch { 'O' => '0', 'I' => '1', 'L' => '1', _ => raw };   // Crockford's forgiving reads
                int value = Alphabet.IndexOf(c);
                if (value < 0)
                    return null;
                buffer = (buffer << 5) | value;
                bits += 5;
                if (bits >= 8)
                {
                    data.Add((byte)(buffer >> (bits - 8)));
                    bits -= 8;
                }
            }
            return data.ToArray();
        }
    }
}
