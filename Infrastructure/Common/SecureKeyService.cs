using ApplicationInterface.Common;
using ApplicationInterface.User;
using System.Globalization;

namespace Infrastructure.Common
{
    public class SecureKeyService : ISecureKeyService
    {
        private const char Separator = '|';
        private const int MaxKeyLength = 1000;

        private readonly IUser _user;

        public SecureKeyService(IUser user)
        {
            _user = user;
        }

        public string Encrypt(string plainText) =>
            _user.EncryptPassword(plainText ?? "", true).Replace("+", "V3M").Replace("/", "M3V");

        public string? Decrypt(string? cipherText)
        {
            if (string.IsNullOrWhiteSpace(cipherText) || cipherText.Length > MaxKeyLength)
                return null;
            try
            {
                return _user.DecryptPassword(cipherText.Trim().Replace(" ", "+"), true);
            }
            catch (Exception ex) when (ex is FormatException or System.Security.Cryptography.CryptographicException or ArgumentException)
            {
                return null;
            }
        }

        public string Protect(params object?[] values)
        {
            var parts = values.Select(v => Convert.ToString(v, CultureInfo.InvariantCulture)?.Trim() ?? "").ToArray();
            if (parts.Any(p => p.Contains(Separator)))
                throw new ArgumentException("A key value cannot contain '|'.", nameof(values));
            return Encrypt(string.Join(Separator, parts));
        }

        public string[]? Unprotect(string? key, int partCount)
        {
            var plain = Decrypt(key);
            if (plain == null)
                return null;
            var parts = plain.Split(Separator);
            return parts.Length == partCount ? parts.Select(p => p.Trim()).ToArray() : null;
        }
    }
}
