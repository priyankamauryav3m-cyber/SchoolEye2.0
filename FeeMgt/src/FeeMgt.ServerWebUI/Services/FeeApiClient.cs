using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using FeeMgt.DomainModel.Common;
using Microsoft.AspNetCore.Components;

namespace FeeMgt.ServerWebUI.Services;

/// <summary>Calls FeeMgt.ServerWebAPI with the signed-in user's bearer token. Every call returns the ApiResponse envelope.</summary>
public sealed class FeeApiClient
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly HttpClient _http; private readonly AuthSession _auth; private readonly NavigationManager _nav; private readonly ILogger<FeeApiClient> _log;

    public FeeApiClient(HttpClient http, AuthSession auth, NavigationManager nav, ILogger<FeeApiClient> log) { _http = http; _auth = auth; _nav = nav; _log = log; }

    public Task<ApiResponse<T>> GetAsync<T>(string url) => SendAsync<T>(new HttpRequestMessage(HttpMethod.Get, url));

    public Task<ApiResponse<T>> PostAsync<T>(string url, object body) =>
        SendAsync<T>(new HttpRequestMessage(HttpMethod.Post, url) { Content = JsonContent.Create(body, body.GetType(), options: Json) });

    public Task<ApiResponse<PostingResult>> PostAsync(string url, object body) => PostAsync<PostingResult>(url, body);

    /// <summary>Downloads a file (e.g. an Excel export). On failure Content is null and Error carries the API message.</summary>
    public async Task<(byte[]? Content, string? FileName, string? Error)> GetFileAsync(string url)
    {
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, url);
            if (_auth.User is { } u) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", u.Token);
            using var response = await _http.SendAsync(request);
            if (response.StatusCode == HttpStatusCode.Unauthorized)
            {
                await _auth.SignOutAsync();
                _nav.NavigateTo("/login", forceLoad: false);
                return (null, null, "Your session has ended. Please sign in again.");
            }
            if (!response.IsSuccessStatusCode)
            {
                var text = await response.Content.ReadAsStringAsync();
                string? msg = null;
                try { msg = JsonSerializer.Deserialize<ApiResponse<object>>(text, Json)?.Message; } catch (JsonException) { }
                return (null, null, string.IsNullOrWhiteSpace(msg) ? $"Server returned {(int)response.StatusCode}." : msg);
            }
            var name = response.Content.Headers.ContentDisposition?.FileNameStar ?? response.Content.Headers.ContentDisposition?.FileName;
            return (await response.Content.ReadAsByteArrayAsync(), name?.Trim('"'), null);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        {
            _log.LogError(ex, "File download {Url} failed", url);
            return (null, null, "Could not reach the FeeMgt API. Check that it is running.");
        }
    }

    private async Task<ApiResponse<T>> SendAsync<T>(HttpRequestMessage request)
    {
        try
        {
            if (_auth.User is { } u) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", u.Token);
            using var response = await _http.SendAsync(request);
            if (response.StatusCode == HttpStatusCode.Unauthorized && !request.RequestUri!.ToString().Contains("auth/login"))
            {
                await _auth.SignOutAsync();
                _nav.NavigateTo("/login", forceLoad: false);
                return ApiResponse<T>.Fail("Your session has ended. Please sign in again.", 2);
            }
            if (response.StatusCode == HttpStatusCode.Forbidden)
                return ApiResponse<T>.Fail("You do not have permission for this action.");
            var text = await response.Content.ReadAsStringAsync();
            if (string.IsNullOrWhiteSpace(text)) return ApiResponse<T>.Fail($"Server returned {(int)response.StatusCode}.", 2);
            return JsonSerializer.Deserialize<ApiResponse<T>>(text, Json) ?? ApiResponse<T>.Fail("Empty response.", 2);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or JsonException)
        {
            _log.LogError(ex, "API call {Url} failed", request.RequestUri);
            return ApiResponse<T>.Fail("Could not reach the FeeMgt API. Check that it is running.", 2);
        }
    }
}
