using ApplicationInterface.Common;
using ApplicationInterface.OnlinePayment;
using ApplicationInterface.SchoolAdmin;
using DomainModel.PaymentGateway;
using Infrastructure.PaymentGateway;
using Infrastructure.PaymentGateway.Paytm;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using System.Net;
using System.Text;

namespace ServerWebAPI.PaymentGateway.Controllers
{
    [ApiController]
    [Route("api/Paytm")]
    [ApiExplorerSettings(GroupName = "Admission")]
    [AllowAnonymous]
    public class PaytmController : ControllerBase
    {
        private const int MaxBodyBytes = 64 * 1024;

        private readonly ISummerActivityRegistration _summerActivity;
        private readonly IOptionalFeePayment _optionalFee;
        private readonly ISecureKeyService _secureKey;
        private readonly PaymentGatewayOptions _options;
        private readonly ILogger<PaytmController> _logger;

        public PaytmController(ISummerActivityRegistration summerActivity, IOptionalFeePayment optionalFee, ISecureKeyService secureKey,
            IConfiguration configuration, ILogger<PaytmController> logger)
        {
            _summerActivity = summerActivity;
            _optionalFee = optionalFee;
            _secureKey = secureKey;
            _options = PaymentGatewayServiceBase.ReadOptions(configuration, PaymentGatewayName.Paytm);
            _logger = logger;
        }

        [HttpGet("Checkout")]
        public IActionResult Checkout([FromQuery] string? mid, [FromQuery] string? orderId)
        {
            try
            {
                if (!PaytmService.IsValidOrderId(mid) || !PaytmService.IsValidOrderId(orderId) || !IsHttpsUrl(_options.BaseUrl))
                {
                    return HtmlPage("Payment link is not valid", "Please go back and start the payment again.", null);
                }

                string action = _options.BaseUrl.TrimEnd('/')
                    + "/theia/api/v1/showPaymentPage?mid=" + Uri.EscapeDataString(mid!)
                    + "&orderId=" + Uri.EscapeDataString(orderId!);

                string form = $$"""
                    <form name="paytm" method="post" action="{{HtmlEncode(action)}}">
                      <input type="hidden" name="mid" value="{{HtmlEncode(mid)}}" />
                      <input type="hidden" name="orderId" value="{{HtmlEncode(orderId)}}" />
                      <input type="hidden" name="txnToken" id="txnToken" value="" />
                    </form>
                    <script>
                      (function () {
                        window.addEventListener('pageshow', function (e) { if (e.persisted) history.back(); });
                        var m = /[#&]t=([A-Za-z0-9_\-]{10,200})(&|$)/.exec(location.hash);
                        if (!m) {
                          if (history.length > 1) { history.back(); return; }
                          document.getElementById('msg').textContent = 'Payment link is not valid. Please go back and start the payment again.';
                          return;
                        }
                        history.replaceState(null, '', location.pathname + location.search);
                        document.getElementById('txnToken').value = m[1];
                        document.forms.paytm.submit();
                      })();
                    </script>
                    """;

                return HtmlPage("Opening Paytm", "Taking you to the secure Paytm payment page. Please do not refresh or close this page.", form);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Paytm checkout page failed");
                return HtmlPage("Payment could not be started", "Please go back and start the payment again.", null);
            }
        }

        [HttpPost("Callback")]
        [RequestSizeLimit(MaxBodyBytes)]
        [IgnoreAntiforgeryToken]
        public async Task<IActionResult> Callback([FromQuery] string? r)
        {
            try
            {
                string body = await ReadBodyAsync();
                if (!string.IsNullOrWhiteSpace(body))
                {
                    bool accepted = await _optionalFee.HandleGatewayWebhookAsync(PaymentGatewayName.Paytm, null, body);
                    if (!accepted)
                    {
                        accepted = await _summerActivity.HandleGatewayWebhookAsync(PaymentGatewayName.Paytm, null, body);
                    }
                    if (!accepted)
                    {
                        _logger.LogWarning("Paytm callback was not accepted");
                    }
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Paytm callback failed");
            }

            try
            {
                string? returnUrl = ReadReturnUrl(r);
                if (returnUrl != null)
                {
                    return Redirect(returnUrl);
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Paytm return link could not be read");
            }

            return HtmlPage("Payment submitted", "Please go back to the school payment page to see the payment status. Please do not pay again.", null);
        }

        private async Task<string> ReadBodyAsync()
        {
            using StreamReader reader = new StreamReader(Request.Body, Encoding.UTF8);
            return await reader.ReadToEndAsync();
        }

        private string? ReadReturnUrl(string? returnKey)
        {
            string[]? parts = _secureKey.Unprotect(returnKey, 2);
            if (parts == null || parts[0] != PaymentGatewayName.PaytmReturnKeyTag)
            {
                return null;
            }

            Uri? returnUri;
            if (!Uri.TryCreate(parts[1], UriKind.Absolute, out returnUri))
            {
                return null;
            }
            if (returnUri.Scheme != Uri.UriSchemeHttps && returnUri.Scheme != Uri.UriSchemeHttp)
            {
                return null;
            }
            return returnUri.ToString();
        }

        private ContentResult HtmlPage(string title, string message, string? extraHtml)
        {
            Response.Headers.CacheControl = "no-store";
            Response.Headers["Referrer-Policy"] = "no-referrer";

            string html = $$"""
                <!DOCTYPE html>
                <html lang="en"><head><meta charset="utf-8" /><meta name="viewport" content="width=device-width, initial-scale=1" />
                <title>{{HtmlEncode(title)}}</title>
                <style>body{font-family:Segoe UI,Arial,sans-serif;background:#f4f6fb;color:#1f2937;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0}
                .box{background:#fff;border-radius:12px;box-shadow:0 6px 24px rgba(0,0,0,.08);padding:32px;max-width:420px;text-align:center}h2{margin:0 0 8px}p{color:#6b7280;margin:0}</style>
                </head><body><div class="box"><h2>{{HtmlEncode(title)}}</h2><p id="msg">{{HtmlEncode(message)}}</p></div>{{extraHtml}}</body></html>
                """;

            return Content(html, "text/html; charset=utf-8");
        }

        private static bool IsHttpsUrl(string? url)
        {
            Uri? uri;
            if (!Uri.TryCreate(url, UriKind.Absolute, out uri))
            {
                return false;
            }
            return uri.Scheme == Uri.UriSchemeHttps;
        }

        private static string HtmlEncode(string? value)
        {
            if (value == null)
            {
                return "";
            }
            return WebUtility.HtmlEncode(value);
        }
    }
}
