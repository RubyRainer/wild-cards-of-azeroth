using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // A very small HTTP server: one request per connection, form fields from the
    // query and the body. Enough for the local API (LobbyAgent) and the server's
    // website (LobbyServer), with nothing to ship.
    static class LobbyHttp
    {
        public const int RequestLimit = 16 * 1024;
        static readonly TimeSpan RequestTimeout = TimeSpan.FromSeconds(10);

        public sealed class Request
        {
            public string Method;
            public string Path;
            public IPAddress Remote;
            public Dictionary<string, string> Headers = new Dictionary<string, string>();
            public Dictionary<string, string> Fields = new Dictionary<string, string>();
            public Dictionary<string, string> Cookies = new Dictionary<string, string>();

            public string Field(string name) => Fields.TryGetValue(name, out string value) ? value : "";

            public string Header(string name) => Headers.TryGetValue(name, out string value) ? value : "";

            public bool FromLoopback => IPAddress.IsLoopback(Remote.IsIPv4MappedToIPv6 ? Remote.MapToIPv4() : Remote);

            // Through Cloudflare's tunnel every request comes from 127.0.0.1;
            // Cloudflare names the visitor's address in CF-Connecting-IP.
            public bool ThroughTunnel => FromLoopback && Headers.ContainsKey("cf-connecting-ip");

            public string Visitor => ThroughTunnel ? Header("cf-connecting-ip") : Remote.ToString();
        }

        public sealed class Response
        {
            public int Status = 200;
            public string ContentType = "text/plain; charset=utf-8";
            public byte[] Body = Array.Empty<byte>();
            public List<(string Name, string Value)> Headers = new List<(string, string)>();

            public static Response Text(int status, string text) =>
                new Response { Status = status, Body = Encoding.UTF8.GetBytes(text ?? "") };

            public static Response Html(string html, int status = 200) =>
                new Response { Status = status, ContentType = "text/html; charset=utf-8", Body = Encoding.UTF8.GetBytes(html) };

            public static Response Redirect(string location)
            {
                Response response = new Response { Status = 303 };
                response.Headers.Add(("Location", location));
                return response;
            }
        }

        public static async Task<Request> ReadRequestAsync(NetworkStream stream, IPAddress remote)
        {
            using CancellationTokenSource timeout = new CancellationTokenSource(RequestTimeout);
            List<byte> raw = new List<byte>();
            byte[] buffer = new byte[4096];
            int headerEnd = -1;
            while (headerEnd < 0)
            {
                int read = await stream.ReadAsync(buffer, timeout.Token);
                if (read == 0 || raw.Count + read > RequestLimit)
                    return null;
                raw.AddRange(buffer.Take(read));
                headerEnd = IndexOf(raw, "\r\n\r\n"u8.ToArray(), 0);
            }
            string head = Encoding.ASCII.GetString(raw.Take(headerEnd).ToArray());
            string[] lines = head.Split("\r\n");
            string[] first = lines[0].Split(' ');
            if (first.Length < 2)
                return null;
            Request request = new Request { Method = first[0].ToUpperInvariant(), Remote = remote };
            string target = first[1];
            int query = target.IndexOf('?');
            request.Path = query < 0 ? target : target.Substring(0, query);
            if (query >= 0)
                ParseForm(target.Substring(query + 1), request.Fields);
            foreach (string line in lines.Skip(1))
            {
                int colon = line.IndexOf(':');
                if (colon > 0)
                    request.Headers[line.Substring(0, colon).Trim().ToLowerInvariant()] = line.Substring(colon + 1).Trim();
            }
            foreach (string part in request.Header("cookie").Split(';', StringSplitOptions.RemoveEmptyEntries))
            {
                int equals = part.IndexOf('=');
                if (equals > 0)
                    request.Cookies[part.Substring(0, equals).Trim()] = part.Substring(equals + 1).Trim();
            }

            if (request.Header("expect").Equals("100-continue", StringComparison.OrdinalIgnoreCase))
                await stream.WriteAsync(Encoding.ASCII.GetBytes("HTTP/1.1 100 Continue\r\n\r\n"), timeout.Token);

            List<byte> body = raw.Skip(headerEnd + 4).ToList();
            if (request.Header("transfer-encoding").Equals("chunked", StringComparison.OrdinalIgnoreCase))
            {
                byte[] decoded = await ReadChunkedAsync(stream, body, timeout.Token);
                if (decoded == null)
                    return null;
                ParseForm(Encoding.UTF8.GetString(decoded), request.Fields);
                return request;
            }
            int length = int.TryParse(request.Header("content-length"), out int n) ? n : 0;
            if (length < 0 || length > RequestLimit)
                return null;
            while (body.Count < length)
            {
                int read = await stream.ReadAsync(buffer, timeout.Token);
                if (read == 0)
                    return null;
                body.AddRange(buffer.Take(read));
            }
            ParseForm(Encoding.UTF8.GetString(body.Take(length).ToArray()), request.Fields);
            return request;
        }

        static async Task<byte[]> ReadChunkedAsync(NetworkStream stream, List<byte> have, CancellationToken cancel)
        {
            List<byte> output = new List<byte>();
            byte[] buffer = new byte[4096];
            int at = 0;
            while (true)
            {
                int lineEnd;
                while ((lineEnd = IndexOf(have, "\r\n"u8.ToArray(), at)) < 0)
                {
                    int read = await stream.ReadAsync(buffer, cancel);
                    if (read == 0 || have.Count + read > RequestLimit * 2)
                        return null;
                    have.AddRange(buffer.Take(read));
                }
                string sizeText = Encoding.ASCII.GetString(have.Skip(at).Take(lineEnd - at).ToArray()).Split(';')[0].Trim();
                if (!int.TryParse(sizeText, System.Globalization.NumberStyles.HexNumber, null, out int size) || size < 0 || output.Count + size > RequestLimit)
                    return null;
                at = lineEnd + 2;
                if (size == 0)
                    return output.ToArray();
                while (have.Count < at + size + 2)
                {
                    int read = await stream.ReadAsync(buffer, cancel);
                    if (read == 0 || have.Count + read > RequestLimit * 2)
                        return null;
                    have.AddRange(buffer.Take(read));
                }
                output.AddRange(have.Skip(at).Take(size));
                at += size + 2;
            }
        }

        public static void ParseForm(string text, Dictionary<string, string> fields)
        {
            foreach (string pair in text.Split('&', StringSplitOptions.RemoveEmptyEntries))
            {
                int equals = pair.IndexOf('=');
                string key = WebUtility.UrlDecode(equals < 0 ? pair : pair.Substring(0, equals));
                string value = equals < 0 ? "" : WebUtility.UrlDecode(pair.Substring(equals + 1));
                fields[key] = value;
            }
        }

        static int IndexOf(List<byte> haystack, byte[] needle, int start)
        {
            for (int i = start; i <= haystack.Count - needle.Length; i++)
            {
                bool match = true;
                for (int j = 0; j < needle.Length && match; j++)
                    match = haystack[i + j] == needle[j];
                if (match)
                    return i;
            }
            return -1;
        }

        public static async Task WriteResponseAsync(NetworkStream stream, Response response)
        {
            string reason = response.Status switch
            {
                200 => "OK", 303 => "See Other", 400 => "Bad Request", 403 => "Forbidden",
                404 => "Not Found", 429 => "Too Many Requests", _ => "Error",
            };
            StringBuilder head = new StringBuilder();
            head.Append($"HTTP/1.0 {response.Status} {reason}\r\n");
            head.Append($"Content-Type: {response.ContentType}\r\n");
            head.Append($"Content-Length: {response.Body.Length}\r\n");
            foreach ((string name, string value) in response.Headers)
                head.Append($"{name}: {value}\r\n");
            head.Append("Connection: close\r\n\r\n");
            try
            {
                await stream.WriteAsync(Encoding.ASCII.GetBytes(head.ToString()));
                await stream.WriteAsync(response.Body);
            }
            catch (Exception)
            {
            }
        }
    }
}
