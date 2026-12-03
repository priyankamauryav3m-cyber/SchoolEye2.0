using ApplicationInterface.SuperAdmin;
using Dapper;
using DomainModel.Admin;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using DomainModel.Common;
using DomainModel.SchoolMaster;
using System.Net;
using System.Text.Json;
using System.Text.RegularExpressions;
using static System.Net.WebRequestMethods;

namespace Infrastructure.SchoolMaster
{
    public class SendSMSService : ISendSMS
    {
        private readonly string _connectionString;
        private readonly HttpClient _http;
        private readonly IConfiguration _config;
        private readonly IHttpClientFactory _httpClientFactory;
        private readonly WhatsAppSettings _whatsApp;
        private readonly SmsSettings _sms;
        private readonly Microsoft.Extensions.Logging.ILogger<SendSMSService>? _logger;
        public SendSMSService(IConfiguration configuration, IHttpClientFactory httpClientFactory, HttpClient http = null, IConfiguration config = null,
            Microsoft.Extensions.Logging.ILogger<SendSMSService>? logger = null)
        {
            _logger = logger;
            _connectionString = configuration.GetValue<string>("DatabaseSettings1:ConnectionString")
            ?? throw new ArgumentNullException("DatabaseSettings1:ConnectionString");
            _http = http;
            _config = config;
            _httpClientFactory = httpClientFactory;
            _whatsApp = configuration.GetSection(WhatsAppSettings.SectionName).Get<WhatsAppSettings>() ?? new WhatsAppSettings();
            _sms = configuration.GetSection(SmsSettings.SectionName).Get<SmsSettings>() ?? new SmsSettings();
        }
        public async Task<string> SaveSMSSentDetails(SMSSentModel model)
        {
            try
            {
                using var db = new SqlConnection(_connectionString);
                await db.OpenAsync();
                var parameters = new DynamicParameters();
                parameters.Add("@GroupCode", model.GroupCode);
                parameters.Add("@BranchCode", model.BranchCode);
                parameters.Add("@SMS_Or_Mail", model.SMS_Or_Mail);
                parameters.Add("@MessageType", model.MessageType);
                parameters.Add("@MessageText", model.MessageText);
                parameters.Add("@SentDate", model.SentDate);
                parameters.Add("@SentBy", model.SentBy);
                parameters.Add("@TotalMsg", model.TotalMsg);
                parameters.Add("@TotalDelivered", model.TotalDelivered);
                parameters.Add("@SMSVendor", model.SMSVendor);
                parameters.Add("@IsValid", model.IsValid);
                parameters.Add("@isAttachment", model.isAttachment);
                parameters.Add("@SMS_EmailSentId",
                    dbType: DbType.String,
                    direction: ParameterDirection.Output,
                    size: 50
                );
                await db.ExecuteAsync(
                    "Msg_UspSMSSentMaster",
                    parameters,
                    commandType: CommandType.StoredProcedure
                );
                return parameters.Get<string>("@SMS_EmailSentId");
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }
        public async Task<bool> SendSmsAsync(string mobileNo, string message)
        {
            if (string.IsNullOrWhiteSpace(mobileNo) || string.IsNullOrWhiteSpace(message))
                return false;
            try
            {
                var apiUrl = _config["SmsGateway:Url"];
                var apiKey = _config["SmsGateway:ApiKey"];
                var senderId = _config["SmsGateway:SenderId"];
                var payload = new Dictionary<string, string>
                {
                    ["apikey"] = apiKey,
                    ["numbers"] = mobileNo,
                    ["sender"] = senderId,
                    ["message"] = message
                };
                var content = new FormUrlEncodedContent(payload);
                var response = await _http.PostAsync(apiUrl, content);
                if (!response.IsSuccessStatusCode)
                    return false;
                var responseText = await response.Content.ReadAsStringAsync();
                return responseText.Contains("success", StringComparison.OrdinalIgnoreCase);
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                throw;
            }
        }

        private const string WhatsAppType = "W";
        private const string SmsType = "S";

        public async Task<WhatsAppRegistrationContact?> GetRegistrationWhatsAppContactAsync(long registrationId, string groupCode, string branchCode)
        {
            using var db = new SqlConnection(_connectionString);
            return await db.QueryFirstOrDefaultAsync<WhatsAppRegistrationContact>("Alert_Usp_GetRegistrationMessageContact",
                new { RegistrationId = registrationId, GroupCode = groupCode, BranchCode = branchCode },
                commandType: CommandType.StoredProcedure);
        }

        public async Task<MessageProviderSettings> GetMessageSettingsAsync(string groupCode, string branchCode)
        {
            using var db = new SqlConnection(_connectionString);
            return await db.QueryFirstOrDefaultAsync<MessageProviderSettings>("Alert_Usp_GetMessageProviderSettings",
                new { GroupCode = groupCode, BranchCode = branchCode },
                commandType: CommandType.StoredProcedure) ?? new MessageProviderSettings();
        }

        public Task<WhatsAppSendResult> SendRegistrationWhatsAppAsync(WhatsAppRegistrationMessageRequest request, string? sentBy, CancellationToken cancellationToken = default)
            => SendAndLogAsync(request, sentBy, WhatsAppType, cancellationToken);

        public Task<WhatsAppSendResult> SendRegistrationSmsAsync(WhatsAppRegistrationMessageRequest request, string? sentBy, CancellationToken cancellationToken = default)
            => SendAndLogAsync(request, sentBy, SmsType, cancellationToken);

        private async Task<WhatsAppSendResult> SendAndLogAsync(WhatsAppRegistrationMessageRequest request, string? sentBy, string type, CancellationToken cancellationToken)
        {
            var alreadySent = await GetAlreadySentAsync(request, type);
            if (alreadySent != null) return alreadySent;

            var log = request.SmsEmailSentId > 0;
            int? rowId = request.ResendSmsEmailId > 0 ? request.ResendSmsEmailId : null;

            if (log && rowId == null)
            {
                try
                {
                    (rowId, _) = await SaveRecipientStatusAsync(request, null, null, 0, false, null, sentBy, type);
                }
                catch (Exception ex)
                {
                    Console.WriteLine($"Exception: {ex.Message}");
                }
            }

            var context = new SendContext();
            var result = await SendToRecipientAsync(request, type, context, cancellationToken);
            if (!log) return result;

            result.LogStatus = result.Success ? 1 : 0;
            try
            {
                var (id, failCount) = await SaveRecipientStatusAsync(request, context.Contact, context.To,
                    (byte)result.LogStatus, !result.Success, rowId, sentBy, type);
                result.SmsEmailId = id;
                result.FailCount = failCount;
                result.StatusSaved = true;
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Exception: {ex.Message}");
                result.SmsEmailId = rowId;
                result.StatusSaved = false;
            }
            return result;
        }

        private async Task<WhatsAppSendResult> SendToRecipientAsync(WhatsAppRegistrationMessageRequest request, string type, SendContext context, CancellationToken cancellationToken)
        {
            var isSms = type == SmsType;
            var channel = isSms ? "SMS" : "WhatsApp";
            var groupCode = request.GroupCode.Trim();
            var branchCode = request.BranchCode.Trim();
            var result = new WhatsAppSendResult
            {
                RegistrationId = request.RegistrationId,
                Provider = isSms ? "Pinnacle SMS" : "Pinnacle",
                MessageType = isSms ? "sms" : null
            };

            if (string.Equals(request.RecipientType, WhatsAppRecipientType.Employee, StringComparison.OrdinalIgnoreCase))
                return Fail(result, WhatsAppFailure.MobileNotAvailable, $"{channel} to employees is not available yet.");

            var contact = await GetRegistrationWhatsAppContactAsync(request.RegistrationId, groupCode, branchCode);
            context.Contact = contact;
            if (contact == null)
                return Fail(result, WhatsAppFailure.RegistrationNotFound, "Registration record was not found.");

            result.RegistrationNo = contact.RegistrationNo;
            result.StudentName = string.Join(" ", new[] { contact.ChildFirstName, contact.ChildMiddleName, contact.ChildLastName }
                .Where(x => !string.IsNullOrWhiteSpace(x)).Select(x => x!.Trim()));

            var numberName = isSms ? "SMS mobile number" : "Father's WhatsApp number";
            var raw = (isSms ? contact.SMSMobileNo : contact.FatherWhatsAppNo)?.Trim();
            if (string.IsNullOrWhiteSpace(raw))
                return Fail(result, WhatsAppFailure.MobileNotAvailable, $"{numberName} is not available for this registration.");

            var countryCode = CountryCode(isSms ? _sms.CountryCode : _whatsApp.CountryCode);
            var full = ToWhatsAppNumber(raw, countryCode);
            context.To = full ?? raw;
            result.MobileNo = PiiMask.Mobile(full ?? raw);
            if (full == null)
                return Fail(result, WhatsAppFailure.InvalidMobile, $"{numberName} is not a valid mobile number.");

            var settings = await GetMessageSettingsAsync(groupCode, branchCode);

            return isSms
                ? await SendSmsAsync(request, contact, result, _sms.MobileWithCountryCode ? full : full[countryCode.Length..], settings, groupCode, branchCode, cancellationToken)
                : await SendWhatsAppAsync(request, result, full, settings, cancellationToken);
        }

        private async Task<WhatsAppSendResult> SendWhatsAppAsync(WhatsAppRegistrationMessageRequest request, WhatsAppSendResult result,
            string to, MessageProviderSettings settings, CancellationToken cancellationToken)
        {
            var token = settings.WhatsAppToken?.Trim();
            var apiKey = settings.WhatsAppApiKey?.Trim();
            if (!string.IsNullOrWhiteSpace(settings.WhatsAppProvider))
                result.Provider = settings.WhatsAppProvider.Trim();

            if (string.IsNullOrWhiteSpace(token) || string.IsNullOrWhiteSpace(apiKey)
                || string.IsNullOrWhiteSpace(_whatsApp.BaseUrl) || !_whatsApp.BaseUrl.Contains("{Token}", StringComparison.Ordinal))
                return Fail(result, WhatsAppFailure.SettingsMissing, "WhatsApp settings (WHATSAPPTOKEN / WHATSAPPAPIKEY) are not configured for this branch.");

            if (!IsPinnacle(settings.WhatsAppProvider, "pinbot"))
                return Fail(result, WhatsAppFailure.SettingsMissing, $"The WhatsApp provider of this branch is '{settings.WhatsAppProvider}'. Only Pinnacle is supported.");

            object payload;
            if (!string.IsNullOrWhiteSpace(request.TemplateName))
            {
                var parameters = (request.TemplateParameters ?? new List<string>())
                    .Select(p => new { type = "text", text = p?.Trim() ?? "" })
                    .ToList();
                result.MessageType = "template";
                result.TemplateName = request.TemplateName.Trim();
                payload = new
                {
                    messaging_product = "whatsapp",
                    recipient_type = "individual",
                    to,
                    type = "template",
                    template = new
                    {
                        name = result.TemplateName,
                        language = new { code = FirstValue(request.LanguageCode, _whatsApp.TemplateLanguageCode, "en") },
                        components = parameters.Count == 0 ? Array.Empty<object>() : new object[] { new { type = "body", parameters } }
                    }
                };
            }
            else
            {
                result.MessageType = "text";
                payload = new
                {
                    messaging_product = "whatsapp",
                    recipient_type = "individual",
                    to,
                    type = "text",
                    text = new { preview_url = false, body = request.Message!.Trim() }
                };
            }

            var url = _whatsApp.BaseUrl.Replace("{Token}", Uri.EscapeDataString(token), StringComparison.Ordinal);
            using var httpRequest = new HttpRequestMessage(HttpMethod.Post, url)
            {
                Content = new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json")
            };
            httpRequest.Headers.TryAddWithoutValidation(FirstValue(_whatsApp.ApiKeyHeaderName, "apikey")!, apiKey);
            httpRequest.Headers.Accept.ParseAdd("application/json");

            var call = await CallProviderAsync(WhatsAppSettings.HttpClientName, httpRequest, _whatsApp.TimeoutSeconds, null, cancellationToken);
            if (call.Failure != null) return Fail(result, call.Failure.Value, $"WhatsApp provider: {call.Error}");

            result.ProviderStatusCode = call.StatusCode;
            result.ProviderResponse = call.Body;
            var (messageId, messageStatus, providerError) = ReadWhatsAppResponse(call.Body);
            result.ProviderMessageId = messageId;
            result.ProviderMessageStatus = messageStatus;

            if (call.IsSuccess && !string.IsNullOrWhiteSpace(messageId))
            {
                result.Success = true;
                result.Message = "WhatsApp message accepted by the provider.";
                return result;
            }
            return ProviderFailed(result, call.StatusCode, "WhatsApp", providerError);
        }

        private async Task<WhatsAppSendResult> SendSmsAsync(WhatsAppRegistrationMessageRequest request, WhatsAppRegistrationContact contact,
            WhatsAppSendResult result, string to, MessageProviderSettings settings, string groupCode, string branchCode, CancellationToken cancellationToken)
        {
            var text = (request.Message ?? "").Trim()
                .Replace("%SN%", result.StudentName ?? "", StringComparison.OrdinalIgnoreCase)
                .Replace("%FN%", contact.FatherName?.Trim() ?? "", StringComparison.OrdinalIgnoreCase)
                .Replace("%ADMNO%", contact.RegistrationNo?.Trim() ?? "", StringComparison.OrdinalIgnoreCase)
                .Replace("%DT%", DateTime.Today.ToString("dd-MM-yyyy"), StringComparison.OrdinalIgnoreCase);
            if (string.IsNullOrWhiteSpace(text))
                return Fail(result, WhatsAppFailure.ProviderRejected, "SMS text is empty.");

            if (!await MatchesSmsTemplateAsync(text, groupCode, branchCode))
                return Fail(result, WhatsAppFailure.TemplateMismatch, "Message does not match the SMS template. Only the {#var#} parts can be changed.");

            return await SendSmsTextAsync(result, to, text, settings, cancellationToken);
        }

        public static string LoginOtpText(string otp, int validMinutes) =>
            $"Your OTP for login is: {otp}\n\nThis code is valid for {validMinutes} minutes. Do not share it with anyone.";

        public async Task<WhatsAppSendResult> SendLoginOtpSmsAsync(string groupCode, string branchCode, string mobileNo, string otp,
            int validMinutes, CancellationToken cancellationToken = default)
        {
            var result = new WhatsAppSendResult { Provider = "Pinnacle SMS", MessageType = "sms" };
            if (string.IsNullOrWhiteSpace(groupCode) || string.IsNullOrWhiteSpace(branchCode))
                return Fail(result, WhatsAppFailure.SettingsMissing, "Group / branch of the user was not found.");

            var countryCode = CountryCode(_sms.CountryCode);
            var full = ToWhatsAppNumber(mobileNo, countryCode);
            result.MobileNo = PiiMask.Mobile(full ?? mobileNo);
            if (full == null)
                return Fail(result, WhatsAppFailure.InvalidMobile, "Mobile number is not valid.");

            var settings = await GetMessageSettingsAsync(groupCode.Trim(), branchCode.Trim());
            var to = _sms.MobileWithCountryCode ? full : full[countryCode.Length..];

            // 1) the branch's registered OTP template (DetSMSEmailText, {#var#} = OTP) - same DLT text as Send Message
            // 2) DefaultSettings LoginOTPMessage  3) default text
            var text = await GetLoginOtpTextAsync(groupCode.Trim(), branchCode.Trim(), otp, validMinutes);
            if (text == null)
            {
                var otpSettings = await GetLoginOtpSettingsAsync(groupCode.Trim(), branchCode.Trim());
                text = !string.IsNullOrWhiteSpace(otpSettings.Message)
                    ? FillLoginOtpMessage(otpSettings.Message, otp, validMinutes)
                    : LoginOtpText(otp, validMinutes);
            }
            var sent = await SendSmsTextAsync(result, to, text, settings, cancellationToken);

            // provider reply for delivery checks (smsjust message id); the OTP itself is not logged
            _logger?.LogInformation(
                "Login OTP SMS {GroupCode}/{BranchCode} to {Mobile} via sender {SenderId}: success={Success}, http={Status}, msgId={MessageId}, reply={Reply}, text={Text}",
                groupCode, branchCode, sent.MobileNo, settings.SmsSenderId, sent.Success, sent.ProviderStatusCode,
                sent.ProviderMessageId, Cut(sent.ProviderResponse, 300), text.Replace(otp, "******"));
            return sent;
        }

        // DefaultSettings: LoginOTPMessage (text with (OTP) / (DURATION); in KeyValue or, when KeyValue is only a
        // label, in Description) and LoginOTPMins (validity in minutes). Latest row of each key wins.
        public async Task<LoginOtpSettings> GetLoginOtpSettingsAsync(string groupCode, string branchCode)
        {
            using var db = new SqlConnection(_connectionString);
            const string sql = @"SELECT UPPER(LTRIM(RTRIM(KeyName))) AS KeyName, KeyValue, Description
                                 FROM DefaultSettings WITH (NOLOCK)
                                 WHERE GroupCode = @GroupCode
                                   AND BranchCode = @BranchCode
                                   AND UPPER(LTRIM(RTRIM(KeyName))) IN ('LOGINOTPMESSAGE', 'LOGINOTPMINS')
                                 ORDER BY DID DESC";
            var rows = (await db.QueryAsync<(string KeyName, string? KeyValue, string? Description)>(sql,
                new { GroupCode = groupCode, BranchCode = branchCode })).ToList();

            var result = new LoginOtpSettings();

            var message = rows.FirstOrDefault(r => r.KeyName == "LOGINOTPMESSAGE");
            result.Message = new[] { message.KeyValue, message.Description }
                .Select(v => v?.Trim())
                .FirstOrDefault(v => !string.IsNullOrWhiteSpace(v) && v.Contains("(OTP)", StringComparison.OrdinalIgnoreCase));

            var mins = rows.FirstOrDefault(r => r.KeyName == "LOGINOTPMINS");
            if (int.TryParse(mins.KeyValue?.Trim(), out var minutes) && minutes is > 0 and <= 60)
                result.Minutes = minutes;

            return result;
        }

        // (OTP) / [OTP] / {OTP} -> otp, (DURATION) -> minutes (any case, like the old SMSDAL)
        private static string FillLoginOtpMessage(string message, string otp, int validMinutes) =>
            message
                .Replace("(OTP)", otp, StringComparison.OrdinalIgnoreCase)
                .Replace("[OTP]", otp, StringComparison.OrdinalIgnoreCase)
                .Replace("{OTP}", otp, StringComparison.OrdinalIgnoreCase)
                .Replace("{#var#}", otp, StringComparison.OrdinalIgnoreCase)
                .Replace("(DURATION)", validMinutes.ToString(), StringComparison.OrdinalIgnoreCase);

        // DLT: the operator delivers only text that matches a registered template, so the OTP text is built from the
        // branch's own SMS template (DetSMSEmailText): 1st {#var#} = OTP, 2nd = minutes.
        // Pick order: template of a message type named "...Login..." (e.g. "Login OTP") -> first template whose text has "OTP".
        // No OTP template -> null.
        private async Task<string?> GetLoginOtpTextAsync(string groupCode, string branchCode, string otp, int validMinutes)
        {
            using var db = new SqlConnection(_connectionString);
            const string sql = @"SELECT TOP (1) t.SMSEmailText
                                 FROM DetSMSEmailText t WITH (NOLOCK)
                                 LEFT JOIN MstMessageType mt WITH (NOLOCK)
                                        ON mt.MessageTypeId = t.MessageTypeId AND mt.GroupCode = t.GroupCode AND mt.BranchCode = t.BranchCode
                                 WHERE t.GroupCode = @GroupCode
                                   AND t.BranchCode = @BranchCode
                                   AND t.IsValid = 1
                                   AND ISNULL(LTRIM(RTRIM(t.WhatsAppTemplateName)), '') = ''
                                   AND t.SMSEmailText LIKE '%{#var#}%'
                                   AND (t.SMSEmailText LIKE '%OTP%' OR mt.MessageType LIKE '%login%')
                                 ORDER BY CASE WHEN mt.MessageType LIKE '%login%' THEN 0 ELSE 1 END,
                                          t.SmsEmailTextId";
            var template = (await db.QueryFirstOrDefaultAsync<string>(sql, new { GroupCode = groupCode, BranchCode = branchCode }))?.Trim();
            if (string.IsNullOrWhiteSpace(template))
                return null;

            // a value glued to the next word ("{#var#}V3M") gets a space after it: "618083 V3M"
            // (the space is part of the variable, so the DLT template still matches)
            var values = new Queue<string>(new[] { otp, validMinutes.ToString() });
            return Regex.Replace(template, @"\{#var#\}", m =>
            {
                var value = values.Count > 0 ? values.Dequeue() : "";
                var next = m.Index + m.Length;
                return value.Length > 0 && next < template.Length && !char.IsWhiteSpace(template[next]) && char.IsLetterOrDigit(template[next])
                    ? value + " "
                    : value;
            }, RegexOptions.IgnoreCase);
        }

        // SMSUserName / SMSPassword / SMSSenderId of the branch (DefaultSettings) + SmsSettings:Url
        private async Task<WhatsAppSendResult> SendSmsTextAsync(WhatsAppSendResult result, string to, string text,
            MessageProviderSettings settings, CancellationToken cancellationToken)
        {
            var userName = settings.SmsUserName?.Trim();
            var password = settings.SmsPassword?.Trim();
            var senderId = settings.SmsSenderId?.Trim();
            if (string.IsNullOrWhiteSpace(userName) || string.IsNullOrWhiteSpace(password) || string.IsNullOrWhiteSpace(senderId)
                || string.IsNullOrWhiteSpace(_sms.Url))
                return Fail(result, WhatsAppFailure.SettingsMissing, "SMS settings (SMSUserName / SMSPassword / SMSSenderId) are not configured for this branch.");

            if (!IsPinnacle(settings.SmsProvider))
                return Fail(result, WhatsAppFailure.SettingsMissing, $"The SMS provider of this branch is '{settings.SmsProvider}'. Only Pinnacle is supported.");

            var url = _sms.Url
                .Replace("{UserName}", Uri.EscapeDataString(userName), StringComparison.OrdinalIgnoreCase)
                .Replace("{Password}", Uri.EscapeDataString(password), StringComparison.OrdinalIgnoreCase)
                .Replace("{SenderId}", Uri.EscapeDataString(senderId), StringComparison.OrdinalIgnoreCase)
                .Replace("{MobileNo}", Uri.EscapeDataString(to), StringComparison.OrdinalIgnoreCase)
                .Replace("{Message}", Uri.EscapeDataString(text), StringComparison.OrdinalIgnoreCase);

            using var httpRequest = new HttpRequestMessage(HttpMethod.Get, url);
            var call = await CallProviderAsync(SmsSettings.HttpClientName, httpRequest, _sms.TimeoutSeconds, password, cancellationToken);
            if (call.Failure != null) return Fail(result, call.Failure.Value, $"SMS provider: {call.Error}");

            result.ProviderStatusCode = call.StatusCode;
            result.ProviderResponse = call.Body;
            var (ok, messageId, error) = ReadSmsResponse(call.Body);
            result.ProviderMessageId = messageId;

            if (call.IsSuccess && ok)
            {
                result.Success = true;
                result.Message = "SMS accepted by the provider.";
                return result;
            }
            return ProviderFailed(result, call.StatusCode, "SMS", error);
        }

        public async Task<SmsBalanceResult> GetSmsBalanceAsync(string groupCode, string branchCode, CancellationToken cancellationToken = default)
        {
            var settings = await GetMessageSettingsAsync(groupCode.Trim(), branchCode.Trim());
            var userName = settings.SmsUserName?.Trim();
            var password = settings.SmsPassword?.Trim();
            if (string.IsNullOrWhiteSpace(_sms.BalanceUrl) || string.IsNullOrWhiteSpace(userName) || string.IsNullOrWhiteSpace(password))
                return new SmsBalanceResult { Success = false, Message = "SMS balance settings are not configured for this branch." };

            var url = _sms.BalanceUrl
                .Replace("{UserName}", Uri.EscapeDataString(userName), StringComparison.OrdinalIgnoreCase)
                .Replace("{Password}", Uri.EscapeDataString(password), StringComparison.OrdinalIgnoreCase);

            using var httpRequest = new HttpRequestMessage(HttpMethod.Get, url);
            var call = await CallProviderAsync(SmsSettings.HttpClientName, httpRequest, _sms.TimeoutSeconds, password, cancellationToken);
            if (call.Failure != null)
                return new SmsBalanceResult { Success = false, Message = $"SMS provider: {call.Error}" };
            if (!call.IsSuccess || string.IsNullOrWhiteSpace(call.Body))
                return new SmsBalanceResult { Success = false, Message = "SMS provider did not return the balance." };

            var number = Regex.Match(call.Body, @"-?\d+(\.\d+)?");
            if (HasFailureKeyword(call.Body) || !number.Success)
                return new SmsBalanceResult { Success = false, Message = Cut(call.Body, 200) };

            return new SmsBalanceResult { Success = true, Balance = number.Value, Message = "SMS balance loaded." };
        }

        private async Task<bool> MatchesSmsTemplateAsync(string text, string groupCode, string branchCode)
        {
            using var db = new SqlConnection(_connectionString);
            const string sql = @"SELECT SMSEmailText
                                 FROM DetSMSEmailText WITH (NOLOCK)
                                 WHERE GroupCode = @GroupCode
                                   AND BranchCode = @BranchCode
                                   AND IsValid = 1
                                   AND ISNULL(LTRIM(RTRIM(WhatsAppTemplateName)), '') = ''
                                   AND ISNULL(LTRIM(RTRIM(SMSEmailText)), '') <> ''";
            var templates = await db.QueryAsync<string>(sql, new { GroupCode = groupCode, BranchCode = branchCode });

            var message = NormalizeSpaces(text);
            foreach (var template in templates)
            {
                var parts = Regex.Split(NormalizeSpaces(template), @"\{#var#\}", RegexOptions.IgnoreCase);
                var pattern = "^" + string.Join(@"[\s\S]*?", parts.Select(Regex.Escape)) + "$";
                try
                {
                    if (Regex.IsMatch(message, pattern, RegexOptions.None, TimeSpan.FromSeconds(1)))
                        return true;
                }
                catch (RegexMatchTimeoutException)
                {
                }
            }
            return false;
        }

        private async Task<(int? SmsEmailId, int FailCount)> SaveRecipientStatusAsync(WhatsAppRegistrationMessageRequest request, WhatsAppRegistrationContact? contact,
            string? mobileNo, byte status, bool addFail, int? rowId, string? sentBy, string type)
        {
            var message = string.IsNullOrWhiteSpace(request.Message)
                ? (string.IsNullOrWhiteSpace(request.TemplateName) ? null : $"Template: {request.TemplateName.Trim()}")
                : request.Message.Trim();

            using var db = new SqlConnection(_connectionString);
            var parameters = new DynamicParameters();
            parameters.Add("@GroupCode", request.GroupCode.Trim());
            parameters.Add("@BranchCode", request.BranchCode.Trim());
            parameters.Add("@SMS_EmailSentId", request.SmsEmailSentId!.Value.ToString());
            parameters.Add("@MessageTypeId", request.MessageTypeId);
            parameters.Add("@MessageText", Cut(message, 1100));
            parameters.Add("@MobileNo", Cut(ToLocalMobile(mobileNo), 50));
            parameters.Add("@SmsEmailRecipient", Cut(contact?.FatherName, 50));
            parameters.Add("@RecipientType", IsEmployee(request.RecipientType) ? WhatsAppRecipientType.Employee : WhatsAppRecipientType.Student);
            parameters.Add("@RecipientId", request.RegistrationId.ToString());
            parameters.Add("@Status", status);
            parameters.Add("@SentBy", Cut(string.IsNullOrWhiteSpace(sentBy) ? "System" : sentBy, 50));
            parameters.Add("@SessionId", request.SessionId);
            parameters.Add("@SmsEmailId", rowId, DbType.Int32, ParameterDirection.InputOutput);
            parameters.Add("@MessageTextType", type);
            parameters.Add("@AddFail", addFail);
            parameters.Add("@FailCount", dbType: DbType.Int32, direction: ParameterDirection.Output);

            await db.ExecuteAsync("Alert_Usp_SaveWhatsAppStatus", parameters, commandType: CommandType.StoredProcedure);
            return (parameters.Get<int?>("@SmsEmailId"), parameters.Get<int?>("@FailCount") ?? 0);
        }

        private async Task<WhatsAppSendResult?> GetAlreadySentAsync(WhatsAppRegistrationMessageRequest request, string type)
        {
            if (!(request.ResendSmsEmailId > 0)) return null;

            using var db = new SqlConnection(_connectionString);
            const string sql = @"SELECT TOP (1) SmsEmailId, [Status], ISNULL(FailCount, 0) AS FailCount, MobileNo
                                 FROM Alert_SmsEmailToBeSend WITH (NOLOCK)
                                 WHERE SmsEmailId = @SmsEmailId
                                   AND GroupCode = @GroupCode
                                   AND BranchCode = @BranchCode
                                   AND MessageTextType = @MessageTextType";
            var row = await db.QueryFirstOrDefaultAsync<SentRow>(sql, new
            {
                SmsEmailId = request.ResendSmsEmailId,
                GroupCode = request.GroupCode.Trim(),
                BranchCode = request.BranchCode.Trim(),
                MessageTextType = type
            });
            if (row == null || row.Status != 1) return null;

            return new WhatsAppSendResult
            {
                Success = true,
                RegistrationId = request.RegistrationId,
                SmsEmailId = row.SmsEmailId,
                LogStatus = 1,
                StatusSaved = true,
                FailCount = row.FailCount,
                MobileNo = PiiMask.Mobile(row.MobileNo),
                Message = "Message was already sent."
            };
        }

        public async Task<List<MessageHistoryRow>> GetMessageHistoryAsync(MessageHistoryRequest request)
        {
            using var db = new SqlConnection(_connectionString);
            var rows = await db.QueryAsync<MessageHistoryRow>("Alert_Usp_GetRecipientMessageHistory", new
            {
                GroupCode = request.GroupCode.Trim(),
                BranchCode = request.BranchCode.Trim(),
                RecipientType = IsEmployee(request.RecipientType) ? WhatsAppRecipientType.Employee : WhatsAppRecipientType.Student,
                RecipientIds = string.Join(",", request.RecipientIds.Where(id => id > 0).Distinct())
            }, commandType: CommandType.StoredProcedure);

            var list = rows.ToList();
            foreach (var row in list)
                row.MobileNo = PiiMask.Mobile(row.MobileNo);
            return list;
        }

        private sealed class SentRow
        {
            public int SmsEmailId { get; set; }
            public byte? Status { get; set; }
            public int FailCount { get; set; }
            public string? MobileNo { get; set; }
        }

        private sealed class SendContext
        {
            public WhatsAppRegistrationContact? Contact { get; set; }
            public string? To { get; set; }
        }

        private readonly record struct ProviderCall(bool IsSuccess, int StatusCode, string Body, WhatsAppFailure? Failure, string? Error);

        private async Task<ProviderCall> CallProviderAsync(string clientName, HttpRequestMessage httpRequest, int timeoutSeconds,
            string? secret, CancellationToken cancellationToken)
        {
            var client = _httpClientFactory.CreateClient(clientName);
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
            timeout.CancelAfter(TimeSpan.FromSeconds(timeoutSeconds > 0 ? timeoutSeconds : 30));
            try
            {
                using var response = await client.SendAsync(httpRequest, timeout.Token);
                var body = (await response.Content.ReadAsStringAsync(timeout.Token)).Trim();
                if (!string.IsNullOrEmpty(secret))
                    body = body.Replace(secret, "***", StringComparison.Ordinal);
                if (body.Length > 4000) body = body[..4000];
                return new ProviderCall(response.IsSuccessStatusCode, (int)response.StatusCode, body, null, null);
            }
            catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
            {
                return new ProviderCall(false, 0, "", WhatsAppFailure.Timeout, "did not respond in time. Please try again.");
            }
            catch (HttpRequestException)
            {
                return new ProviderCall(false, 0, "", WhatsAppFailure.ProviderUnreachable, "unable to connect.");
            }
        }

        private static WhatsAppSendResult ProviderFailed(WhatsAppSendResult result, int statusCode, string channel, string? error)
        {
            if (statusCode is (int)HttpStatusCode.Unauthorized or (int)HttpStatusCode.Forbidden)
                return Fail(result, WhatsAppFailure.InvalidCredentials, $"{channel} provider rejected the credentials.");
            return Fail(result, WhatsAppFailure.ProviderRejected, string.IsNullOrWhiteSpace(error)
                ? $"{channel} provider did not accept the message."
                : $"{channel} provider did not accept the message: {error}");
        }

        private static WhatsAppSendResult Fail(WhatsAppSendResult result, WhatsAppFailure failure, string message)
        {
            result.Success = false;
            result.Failure = failure;
            result.Message = message;
            return result;
        }

        private static bool IsPinnacle(string? provider, params string[] aliases) =>
            string.IsNullOrWhiteSpace(provider)
            || provider.Contains("pinnacle", StringComparison.OrdinalIgnoreCase)
            || aliases.Any(a => provider.Contains(a, StringComparison.OrdinalIgnoreCase));

        private static bool IsEmployee(string? recipientType) =>
            string.Equals(recipientType, WhatsAppRecipientType.Employee, StringComparison.OrdinalIgnoreCase);

        private static string CountryCode(string? value) => string.IsNullOrWhiteSpace(value) ? "91" : value.Trim();

        private static string? FirstValue(params string?[] values) =>
            values.FirstOrDefault(v => !string.IsNullOrWhiteSpace(v))?.Trim();

        private static string NormalizeSpaces(string value) => Regex.Replace(value.Trim(), @"\s+", " ");

        private bool HasFailureKeyword(string body) =>
            (_sms.FailureKeywords ?? new List<string>()).Any(k => !string.IsNullOrWhiteSpace(k) && body.Contains(k, StringComparison.OrdinalIgnoreCase));

        private static string? Cut(string? value, int length)
        {
            if (string.IsNullOrWhiteSpace(value)) return null;
            value = value.Trim();
            return value.Length > length ? value[..length] : value;
        }

        private static string? ToWhatsAppNumber(string? raw, string countryCode)
        {
            var digits = Regex.Replace(raw ?? "", @"\D", "");
            if (digits.StartsWith("00")) digits = digits[2..];
            if (digits.Length == 11 && digits.StartsWith("0")) digits = digits[1..];

            var cc = CountryCode(countryCode);
            if (digits.Length == 10 && Regex.IsMatch(digits, ValidMobileNoAttribute.Pattern))
                return cc + digits;
            if (digits.Length == 10 + cc.Length && digits.StartsWith(cc) && Regex.IsMatch(digits[cc.Length..], ValidMobileNoAttribute.Pattern))
                return digits;
            return null;
        }

        private string? ToLocalMobile(string? number)
        {
            if (string.IsNullOrWhiteSpace(number)) return null;
            var cc = CountryCode(_whatsApp.CountryCode);
            var full = ToWhatsAppNumber(number, cc);
            return full != null && full.StartsWith(cc) ? full[cc.Length..] : number.Trim();
        }

        private static (string? MessageId, string? Status, string? Error) ReadWhatsAppResponse(string body)
        {
            if (string.IsNullOrWhiteSpace(body)) return (null, null, null);
            try
            {
                using var doc = JsonDocument.Parse(body);
                var root = doc.RootElement;
                if (root.ValueKind != JsonValueKind.Object) return (null, null, null);

                string? id = null, status = null, error = null;
                if (root.TryGetProperty("messages", out var messages) && messages.ValueKind == JsonValueKind.Array && messages.GetArrayLength() > 0)
                {
                    var first = messages[0];
                    if (first.TryGetProperty("id", out var idProp)) id = idProp.ToString();
                    if (first.TryGetProperty("message_status", out var st)) status = st.ToString();
                }
                if (root.TryGetProperty("error", out var err))
                    error = err.ValueKind == JsonValueKind.Object && err.TryGetProperty("message", out var em) ? em.ToString() : err.ToString();
                else if (root.TryGetProperty("message", out var msg) && msg.ValueKind == JsonValueKind.String)
                    error = msg.GetString();
                return (id, status, error);
            }
            catch (JsonException)
            {
                return (null, null, null);
            }
        }

        private (bool Ok, string? MessageId, string? Error) ReadSmsResponse(string body)
        {
            if (string.IsNullOrWhiteSpace(body)) return (false, null, "Empty response.");

            if (body.StartsWith("{") || body.StartsWith("["))
            {
                try
                {
                    using var doc = JsonDocument.Parse(body);
                    var root = doc.RootElement.ValueKind == JsonValueKind.Array && doc.RootElement.GetArrayLength() > 0
                        ? doc.RootElement[0] : doc.RootElement;
                    if (root.ValueKind == JsonValueKind.Object)
                    {
                        static string? Prop(JsonElement e, string name)
                        {
                            foreach (var p in e.EnumerateObject())
                                if (string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase))
                                    return p.Value.ValueKind is JsonValueKind.String or JsonValueKind.Number ? p.Value.ToString() : null;
                            return null;
                        }

                        var status = Prop(root, "status");
                        var code = Prop(root, "code");
                        var id = Prop(root, "uniqueid") ?? Prop(root, "msgid") ?? Prop(root, "messageid");
                        if (id == null && root.TryGetProperty("data", out var data) && data.ValueKind == JsonValueKind.Array
                            && data.GetArrayLength() > 0 && data[0].ValueKind == JsonValueKind.Object)
                            id = Prop(data[0], "uniqueid") ?? Prop(data[0], "msgid");
                        var error = Prop(root, "msg") ?? Prop(root, "message") ?? Prop(root, "description");

                        var ok = string.Equals(status, "success", StringComparison.OrdinalIgnoreCase)
                                 && (string.IsNullOrWhiteSpace(code) || code == "200");
                        return (ok, id, ok ? null : (error ?? code ?? status));
                    }
                }
                catch (JsonException)
                {
                }
            }

            return HasFailureKeyword(body) ? (false, null, Cut(body, 200)) : (true, Cut(body, 100), null);
        }
    }
}
