using System.Security.Cryptography;
using System.Text;

namespace Infrastructure.PaymentGateway.Paytm
{
    public static class PaytmChecksum
    {
        private const int SaltLength = 4;
        private static readonly byte[] Iv = Encoding.ASCII.GetBytes("@@@@&&&&####$$$$");

        public static string Generate(string body, string merchantKey)
        {
            var salt = Convert.ToBase64String(RandomNumberGenerator.GetBytes(SaltLength * 3 / 4));
            return Encrypt(Hash(body, salt), merchantKey);
        }

        public static string Generate(IDictionary<string, string?> parameters, string merchantKey) =>
            Generate(JoinParameters(parameters), merchantKey);

        public static bool Verify(string body, string merchantKey, string? checksum)
        {
            if (string.IsNullOrWhiteSpace(checksum) || string.IsNullOrEmpty(merchantKey))
                return false;

            var expected = Decrypt(checksum.Trim(), merchantKey);
            if (expected == null || expected.Length <= SaltLength)
                return false;

            var actual = Hash(body, expected[^SaltLength..]);
            return CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(expected), Encoding.UTF8.GetBytes(actual));
        }

        public static bool Verify(IDictionary<string, string?> parameters, string merchantKey, string? checksum) =>
            Verify(JoinParameters(parameters), merchantKey, checksum);

        private static string JoinParameters(IDictionary<string, string?> parameters) =>
            string.Join("|", parameters
                .Where(p => !string.Equals(p.Key, "CHECKSUMHASH", StringComparison.Ordinal))
                .OrderBy(p => p.Key, StringComparer.Ordinal)
                .Select(p => p.Value == null || string.Equals(p.Value, "null", StringComparison.OrdinalIgnoreCase) ? "" : p.Value));

        private static string Hash(string body, string salt) =>
            Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(body + "|" + salt))).ToLowerInvariant() + salt;

        private static string Encrypt(string value, string merchantKey)
        {
            using var aes = CreateAes(merchantKey);
            return Convert.ToBase64String(aes.EncryptCbc(Encoding.UTF8.GetBytes(value), Iv, PaddingMode.PKCS7));
        }

        private static string? Decrypt(string value, string merchantKey)
        {
            try
            {
                using var aes = CreateAes(merchantKey);
                return Encoding.UTF8.GetString(aes.DecryptCbc(Convert.FromBase64String(value), Iv, PaddingMode.PKCS7));
            }
            catch (Exception ex) when (ex is FormatException or CryptographicException or ArgumentException)
            {
                return null;
            }
        }

        private static Aes CreateAes(string merchantKey)
        {
            var aes = Aes.Create();
            aes.Key = Encoding.UTF8.GetBytes(merchantKey);
            return aes;
        }
    }
}
