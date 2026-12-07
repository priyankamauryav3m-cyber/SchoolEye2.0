using System.Security.Cryptography;
using System.Text;

namespace Infrastructure.PaymentGateway.Paytm
{
    public static class PaytmChecksum
    {
        private const int SaltLength = 4;
        private const int SaltRandomBytes = 3;
        private const string ChecksumField = "CHECKSUMHASH";
        private static readonly byte[] Iv = Encoding.ASCII.GetBytes("@@@@&&&&####$$$$");

        public static string Generate(string body, string merchantKey)
        {
            byte[] randomBytes = RandomNumberGenerator.GetBytes(SaltRandomBytes);
            string salt = Convert.ToBase64String(randomBytes);
            string hashWithSalt = Hash(body, salt);
            return Encrypt(hashWithSalt, merchantKey);
        }

        public static string Generate(IDictionary<string, string?> parameters, string merchantKey)
        {
            string body = JoinParameters(parameters);
            return Generate(body, merchantKey);
        }

        public static bool Verify(string body, string merchantKey, string? checksum)
        {
            if (string.IsNullOrWhiteSpace(checksum) || string.IsNullOrEmpty(merchantKey))
            {
                return false;
            }

            string? expected = Decrypt(checksum.Trim(), merchantKey);
            if (expected == null || expected.Length <= SaltLength)
            {
                return false;
            }

            string salt = expected.Substring(expected.Length - SaltLength);
            string actual = Hash(body, salt);

            byte[] expectedBytes = Encoding.UTF8.GetBytes(expected);
            byte[] actualBytes = Encoding.UTF8.GetBytes(actual);
            return CryptographicOperations.FixedTimeEquals(expectedBytes, actualBytes);
        }

        public static bool Verify(IDictionary<string, string?> parameters, string merchantKey, string? checksum)
        {
            string body = JoinParameters(parameters);
            return Verify(body, merchantKey, checksum);
        }

        private static string JoinParameters(IDictionary<string, string?> parameters)
        {
            List<string> keys = new List<string>();
            foreach (string key in parameters.Keys)
            {
                if (!string.Equals(key, ChecksumField, StringComparison.Ordinal))
                {
                    keys.Add(key);
                }
            }
            keys.Sort(StringComparer.Ordinal);

            List<string> values = new List<string>();
            foreach (string key in keys)
            {
                string? value = parameters[key];
                if (value == null || string.Equals(value, "null", StringComparison.OrdinalIgnoreCase))
                {
                    values.Add("");
                }
                else
                {
                    values.Add(value);
                }
            }
            return string.Join("|", values);
        }

        private static string Hash(string body, string salt)
        {
            byte[] data = Encoding.UTF8.GetBytes(body + "|" + salt);
            byte[] hash = SHA256.HashData(data);
            string hex = Convert.ToHexString(hash).ToLowerInvariant();
            return hex + salt;
        }

        private static string Encrypt(string value, string merchantKey)
        {
            using Aes aes = CreateAes(merchantKey);
            byte[] plain = Encoding.UTF8.GetBytes(value);
            byte[] encrypted = aes.EncryptCbc(plain, Iv, PaddingMode.PKCS7);
            return Convert.ToBase64String(encrypted);
        }

        private static string? Decrypt(string value, string merchantKey)
        {
            try
            {
                using Aes aes = CreateAes(merchantKey);
                byte[] encrypted = Convert.FromBase64String(value);
                byte[] plain = aes.DecryptCbc(encrypted, Iv, PaddingMode.PKCS7);
                return Encoding.UTF8.GetString(plain);
            }
            catch (FormatException)
            {
                return null;
            }
            catch (CryptographicException)
            {
                return null;
            }
            catch (ArgumentException)
            {
                return null;
            }
        }

        private static Aes CreateAes(string merchantKey)
        {
            Aes aes = Aes.Create();
            aes.Key = Encoding.UTF8.GetBytes(merchantKey);
            return aes;
        }
    }
}
