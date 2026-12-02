namespace ApplicationInterface.Common
{
    public interface ISecureKeyService
    {
        string Encrypt(string plainText);

        string? Decrypt(string? cipherText);

        string Protect(params object?[] values);

        string[]? Unprotect(string? key, int partCount);
    }
}
