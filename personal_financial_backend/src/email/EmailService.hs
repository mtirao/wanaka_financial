-- | Pluggable transactional email delivery for account lifecycle flows
-- (email verification, password reset, security notices).
-- Supports Resend (recommended), Postmark, and a zero-dependency console/log
-- provider for local development and tests.
module EmailService
  ( EmailProvider (..),
    parseEmailProvider,
    EmailConfig (..),
    defaultEmailConfig,
    EmailMessage (..),
    EmailEnv (..),
    newEmailEnv,
    newStubEmailEnv,
    buildVerificationEmail,
    buildPasswordResetEmail,
    buildPasswordChangedEmail,
    buildInviteEmail,
    sendVerificationEmail,
    sendPasswordResetEmail,
    sendPasswordChangedEmail,
    sendInviteEmail,
  )
where

import Control.Exception (try)
import Data.Aeson (Value, encode, object, (.=))
import qualified Data.ByteString.Lazy as BL
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Data.Text.IO as TIO
import Network.HTTP.Client
  ( HttpException,
    Manager,
    Request (..),
    RequestBody (RequestBodyLBS),
    Response,
    httpLbs,
    parseRequest,
    responseBody,
    responseStatus,
    responseTimeoutMicro,
  )
import Network.HTTP.Types (Header, hAccept, hAuthorization, hContentType, hUserAgent, statusCode)
import Network.HTTP.Types.URI (urlEncode)
import System.Environment (lookupEnv)
import System.IO (stderr)

data EmailProvider
  = EmailProviderLog
  | EmailProviderResend
  | EmailProviderPostmark
  deriving stock (Eq, Show)

parseEmailProvider :: Text -> EmailProvider
parseEmailProvider raw =
  case T.toLower (T.strip raw) of
    "resend" -> EmailProviderResend
    "postmark" -> EmailProviderPostmark
    _ -> EmailProviderLog

data EmailConfig = EmailConfig
  { emailProvider :: EmailProvider,
    fromAddress :: Text,
    apiKeyEnv :: Text,
    appBaseUrl :: Text,
    timeoutSeconds :: Int
  }
  deriving stock (Eq, Show)

defaultEmailConfig :: EmailConfig
defaultEmailConfig =
  EmailConfig
    { emailProvider = EmailProviderLog,
      fromAddress = "Wanaka Personal Financial <no-reply@localhost>",
      apiKeyEnv = "RESEND_API_KEY",
      appBaseUrl = "http://localhost:5173",
      timeoutSeconds = 10
    }

data EmailMessage = EmailMessage
  { toAddress :: Text,
    subject :: Text,
    textBody :: Text,
    htmlBody :: Text
  }
  deriving stock (Eq, Show)

data EmailEnv = EmailEnv
  { emailConfig :: EmailConfig,
    sendMessageFn :: EmailMessage -> IO (Either Text ()),
    logWarningFn :: Text -> IO ()
  }

-- | Live environment backed by Resend, Postmark, or stderr console logging.
newEmailEnv :: Manager -> EmailConfig -> IO EmailEnv
newEmailEnv manager cfg =
  pure
    EmailEnv
      { emailConfig = cfg,
        sendMessageFn = deliverMessage manager cfg,
        logWarningFn = \msg -> TIO.hPutStrLn stderr ("[email] " <> msg)
      }

-- | Deterministic environment for unit/WAI tests (no outbound network calls).
newStubEmailEnv :: EmailConfig -> (EmailMessage -> IO (Either Text ())) -> IO EmailEnv
newStubEmailEnv cfg sendFn =
  pure
    EmailEnv
      { emailConfig = cfg,
        sendMessageFn = sendFn,
        logWarningFn = \_ -> pure ()
      }

-- ---------------------------------------------------------- Email builders

buildActionUrl :: Text -> Text -> Text -> Text
buildActionUrl baseUrl path token =
  let cleanBase = T.dropWhileEnd (== '/') (T.strip baseUrl)
      encodedTok = TE.decodeUtf8 (urlEncode True (TE.encodeUtf8 token))
   in cleanBase <> path <> "?token=" <> encodedTok

buildVerificationEmail :: Text -> Text -> Text -> EmailMessage
buildVerificationEmail appBaseUrl recipient token =
  let link = buildActionUrl appBaseUrl "/verify-email" token
      plain =
        T.unlines
          [ "Welcome to Wanaka Personal Financial!",
            "",
            "Confirm your email address by opening this link (valid for 24 hours):",
            link,
            "",
            "If you are verifying inside the mobile app, you can paste this token:",
            token,
            "",
            "If you didn't create this account, you can safely ignore this email."
          ]
      html =
        renderEmailLayout
          EmailTemplate
            { preheader = "Confirm your email address to complete your Wanaka Personal Financial setup.",
              eyebrow = "Email Verification",
              headline = "Confirm your email address",
              accentHeadline = "Welcome to Wanaka.",
              lead = "Thanks for joining Wanaka Personal Financial — your private, multi-currency workspace for net worth, spending, and investing. Click below to verify your email address.",
              cta = Just ("Verify email address", link),
              expiryNote = Just "This link expires in 24 hours and can only be used once.",
              tokenBox = Just ("Verifying in the iOS or Android app? Paste this single-use token:", token),
              footnote = "If you didn't create a Wanaka Personal Financial account, you can safely ignore this email."
            }
   in EmailMessage
        { toAddress = recipient,
          subject = "Verify your Wanaka Personal Financial email",
          textBody = plain,
          htmlBody = html
        }

buildPasswordResetEmail :: Text -> Text -> Text -> EmailMessage
buildPasswordResetEmail appBaseUrl recipient token =
  let link = buildActionUrl appBaseUrl "/reset-password" token
      plain =
        T.unlines
          [ "We received a request to reset your Wanaka Personal Financial password.",
            "",
            "Reset your password by opening this link (valid for 1 hour):",
            link,
            "",
            "If you are resetting inside the mobile app, paste this single-use token:",
            token,
            "",
            "If you didn't request a password reset, you can safely ignore this email."
          ]
      html =
        renderEmailLayout
          EmailTemplate
            { preheader = "Use this single-use link to reset your Wanaka Personal Financial password within 1 hour.",
              eyebrow = "Password Reset",
              headline = "Reset your password",
              accentHeadline = "Back into your workspace.",
              lead = "We received a request to reset the password for your Wanaka Personal Financial account. Completing this reset will sign out all existing sessions across your devices.",
              cta = Just ("Reset password", link),
              expiryNote = Just "This link expires in 1 hour and can only be used once.",
              tokenBox = Just ("Resetting in the iOS or Android app? Paste this single-use token:", token),
              footnote = "If you didn't request a password reset, no changes were made to your account and you can safely ignore this email."
            }
   in EmailMessage
        { toAddress = recipient,
          subject = "Reset your Wanaka Personal Financial password",
          textBody = plain,
          htmlBody = html
        }

buildPasswordChangedEmail :: Text -> EmailMessage
buildPasswordChangedEmail recipient =
  let plain =
        T.unlines
          [ "Your Wanaka Personal Financial password was just changed.",
            "",
            "For your security, all existing sessions on other devices have been signed out.",
            "If you did not make this change, reset your password immediately."
          ]
      html =
        renderEmailLayout
          EmailTemplate
            { preheader = "Your Wanaka Personal Financial password was updated and all active sessions were signed out.",
              eyebrow = "Security Notice",
              headline = "Your password was changed",
              accentHeadline = "All sessions signed out.",
              lead = "Your Wanaka Personal Financial password was just updated. For your security, every active session across web, Apple, and Android devices has been revoked.",
              cta = Nothing,
              expiryNote = Nothing,
              tokenBox = Nothing,
              footnote = "If you did not make this change, reset your password immediately from the sign-in screen."
            }
   in EmailMessage
        { toAddress = recipient,
          subject = "Your Wanaka Personal Financial password was changed",
          textBody = plain,
          htmlBody = html
        }

data EmailTemplate = EmailTemplate
  { preheader :: Text,
    eyebrow :: Text,
    headline :: Text,
    accentHeadline :: Text,
    lead :: Text,
    cta :: Maybe (Text, Text),
    expiryNote :: Maybe Text,
    tokenBox :: Maybe (Text, Text),
    footnote :: Text
  }

-- | Table-based, inline-styled HTML template mirroring the Wanaka homepage
-- (slate-950 header, emerald->sky brand gradient, crisp white card on slate-50).
renderEmailLayout :: EmailTemplate -> Text
renderEmailLayout tpl =
  "<!doctype html>"
    <> "<html lang=\"en\">"
    <> "<head>"
    <> "<meta charset=\"utf-8\">"
    <> "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
    <> "<title>"
    <> escapeHtml tpl.headline
    <> "</title>"
    <> "</head>"
    <> "<body style=\"margin:0;padding:0;background-color:#f8fafc;font-family:'Inter',-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#0f172a;-webkit-font-smoothing:antialiased;\">"
    -- Hidden inbox preheader
    <> "<div style=\"display:none;max-height:0;overflow:hidden;opacity:0;mso-hide:all;\">"
    <> escapeHtml tpl.preheader
    <> "</div>"
    -- Outer canvas table
    <> "<table role=\"presentation\" width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\" style=\"background-color:#f8fafc;padding:32px 16px;\">"
    <> "<tr><td align=\"center\">"
    -- Main card container (max 560px)
    <> "<table role=\"presentation\" width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\" style=\"max-width:560px;background-color:#ffffff;border:1px solid #e2e8f0;border-radius:20px;overflow:hidden;box-shadow:0 12px 32px rgba(15,23,42,0.06);\">"
    -- Dark slate-950 hero header with emerald->sky brand mark (matches HomePage & Login BrandPanel)
    <> "<tr><td style=\"background-color:#020617;background-image:linear-gradient(135deg,#020617 0%,#0f172a 65%,#064e3b 100%);padding:28px 32px;\">"
    <> "<table role=\"presentation\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\"><tr>"
    <> "<td valign=\"middle\" style=\"width:38px;height:38px;border-radius:11px;background-color:#10b981;background-image:linear-gradient(135deg,#10b981 0%,#0ea5e9 100%);text-align:center;vertical-align:middle;font-size:19px;font-weight:700;color:#ffffff;line-height:38px;\">W</td>"
    <> "<td valign=\"middle\" style=\"padding-left:12px;\">"
    <> "<div style=\"font-size:16px;font-weight:700;color:#ffffff;letter-spacing:-0.01em;line-height:1.2;\">Wanaka Personal Financial</div>"
    <> "<div style=\"font-size:12px;color:#94a3b8;margin-top:2px;\">Private Personal Finance &middot; Multi-Currency</div>"
    <> "</td></tr></table>"
    <> "</td></tr>"
    -- Card body
    <> "<tr><td style=\"padding:32px;\">"
    -- Eyebrow pill
    <> "<div style=\"display:inline-block;padding:5px 12px;border-radius:999px;background-color:#ecfdf5;border:1px solid #a7f3d0;color:#047857;font-size:12px;font-weight:600;letter-spacing:0.01em;\">"
    <> escapeHtml tpl.eyebrow
    <> "</div>"
    -- Headline + accent subheadline
    <> "<h1 style=\"margin:18px 0 4px 0;font-size:26px;line-height:1.2;font-weight:700;letter-spacing:-0.02em;color:#0f172a;\">"
    <> escapeHtml tpl.headline
    <> "</h1>"
    <> "<p style=\"margin:0 0 18px 0;font-size:16px;line-height:1.4;font-weight:600;color:#059669;\">"
    <> escapeHtml tpl.accentHeadline
    <> "</p>"
    -- Lead copy
    <> "<p style=\"margin:0 0 24px 0;font-size:15px;line-height:1.65;color:#475569;\">"
    <> escapeHtml tpl.lead
    <> "</p>"
    -- Optional CTA button
    <> maybe "" renderCta tpl.cta
    -- Optional expiry line
    <> maybe "" renderExpiry tpl.expiryNote
    -- Optional mobile token card
    <> maybe "" renderTokenBox tpl.tokenBox
    -- Optional fallback plain URL
    <> maybe "" (\(_, url) -> renderFallbackLink url) tpl.cta
    -- Divider & footnote
    <> "<hr style=\"border:none;border-top:1px solid #e2e8f0;margin:26px 0 18px 0;\">"
    <> "<p style=\"margin:0;font-size:13px;line-height:1.6;color:#64748b;\">"
    <> escapeHtml tpl.footnote
    <> "</p>"
    <> "</td></tr>"
    -- Subtle trust footer bar mirroring HomePage hero trust badges
    <> "<tr><td style=\"background-color:#f8fafc;border-top:1px solid #e2e8f0;padding:18px 32px;text-align:center;\">"
    <> "<p style=\"margin:0;font-size:12px;font-weight:500;color:#64748b;line-height:1.6;\">"
    <> "<span style=\"color:#059669;\">&#10003;</span> No ads or data selling &nbsp;&middot;&nbsp; "
    <> "<span style=\"color:#059669;\">&#10003;</span> HttpOnly session security &nbsp;&middot;&nbsp; "
    <> "<span style=\"color:#059669;\">&#10003;</span> Web, Apple &amp; Android"
    <> "</p>"
    <> "</td></tr>"
    <> "</table>"
    -- Outer small copyright / tagline
    <> "<p style=\"margin:18px 0 0 0;font-size:12px;color:#94a3b8;text-align:center;\">"
    <> "Wanaka Personal Financial &mdash; Your finances, clearly and privately."
    <> "</p>"
    <> "</td></tr></table>"
    <> "</body></html>"

renderCta :: (Text, Text) -> Text
renderCta (label, url) =
  "<table role=\"presentation\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\" style=\"margin:0 0 16px 0;\"><tr>"
    <> "<td align=\"center\" style=\"border-radius:12px;background-color:#059669;background-image:linear-gradient(90deg,#10b981 0%,#0ea5e9 100%);\">"
    <> "<a href=\""
    <> escapeHtml url
    <> "\" target=\"_blank\" style=\"display:inline-block;padding:14px 28px;font-size:15px;font-weight:600;color:#ffffff;text-decoration:none;border-radius:12px;\">"
    <> escapeHtml label
    <> " &rarr;</a>"
    <> "</td></tr></table>"

renderExpiry :: Text -> Text
renderExpiry note =
  "<p style=\"margin:0 0 22px 0;font-size:13px;color:#64748b;\">"
    <> escapeHtml note
    <> "</p>"

renderTokenBox :: (Text, Text) -> Text
renderTokenBox (caption, tok) =
  "<table role=\"presentation\" width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\" style=\"margin:0 0 18px 0;background-color:#f8fafc;border:1px solid #e2e8f0;border-radius:12px;\">"
    <> "<tr><td style=\"padding:14px 16px;\">"
    <> "<div style=\"font-size:12px;font-weight:500;color:#64748b;margin-bottom:8px;\">"
    <> escapeHtml caption
    <> "</div>"
    <> "<div style=\"font-family:ui-monospace,SFMono-Regular,Menlo,Monaco,Consolas,monospace;font-size:13px;font-weight:600;color:#0f172a;word-break:break-all;letter-spacing:0.02em;\">"
    <> escapeHtml tok
    <> "</div>"
    <> "</td></tr></table>"

renderFallbackLink :: Text -> Text
renderFallbackLink url =
  "<p style=\"margin:0;font-size:12px;line-height:1.5;color:#94a3b8;\">"
    <> "Button not working? Copy and paste this link into your browser:<br>"
    <> "<a href=\""
    <> escapeHtml url
    <> "\" style=\"color:#059669;word-break:break-all;text-decoration:underline;\">"
    <> escapeHtml url
    <> "</a></p>"

buildInviteEmail :: Text -> Text -> Text -> Maybe Int -> EmailMessage
buildInviteEmail appBaseUrl recipient code mDays =
  let cleanBase = T.dropWhileEnd (== '/') (T.strip appBaseUrl)
      encodedCode = TE.decodeUtf8 (urlEncode True (TE.encodeUtf8 code))
      link = cleanBase <> "/register?invite=" <> encodedCode
      expiryText = case mDays of
        Just 1 -> Just "This invitation expires in 1 day."
        Just d | d > 1 -> Just ("This invitation expires in " <> T.pack (show d) <> " days.")
        _ -> Nothing
      plain =
        T.unlines $
          [ "You're invited to join Wanaka Personal Financial!",
            "",
            "Create your account using this link:",
            link,
            "",
            "Your beta invite code:",
            code
          ]
            ++ maybe [] (\e -> ["", e]) expiryText
            ++ [ "",
                 "If you weren't expecting this invitation, you can safely ignore this email."
               ]
      html =
        renderEmailLayout
          EmailTemplate
            { preheader = "You've been invited to join Wanaka Personal Financial. Use your beta invite code to create your account.",
              eyebrow = "Beta Invitation",
              headline = "You're invited to Wanaka",
              accentHeadline = "Your finances, clearly and privately.",
              lead = "You've been invited to try Wanaka Personal Financial — a calm, private, multi-currency workspace for your net worth, assets, debts, expenses, shopping prices, and investor profile.",
              cta = Just ("Accept invitation & create account", link),
              expiryNote = expiryText,
              tokenBox = Just ("Using the iOS or Android app? Enter this invite code when creating your account:", code),
              footnote = "If you weren't expecting this invitation, you can safely ignore this email."
            }
   in EmailMessage
        { toAddress = recipient,
          subject = "You're invited to Wanaka Personal Financial",
          textBody = plain,
          htmlBody = html
        }

sendVerificationEmail :: EmailEnv -> Text -> Text -> IO (Either Text ())
sendVerificationEmail env recipient token =
  sendLogged env (buildVerificationEmail env.emailConfig.appBaseUrl recipient token)

sendPasswordResetEmail :: EmailEnv -> Text -> Text -> IO (Either Text ())
sendPasswordResetEmail env recipient token =
  sendLogged env (buildPasswordResetEmail env.emailConfig.appBaseUrl recipient token)

sendPasswordChangedEmail :: EmailEnv -> Text -> IO (Either Text ())
sendPasswordChangedEmail env recipient =
  sendLogged env (buildPasswordChangedEmail recipient)

sendInviteEmail :: EmailEnv -> Text -> Text -> Maybe Int -> IO (Either Text ())
sendInviteEmail env recipient code mDays =
  sendLogged env (buildInviteEmail env.emailConfig.appBaseUrl recipient code mDays)

sendLogged :: EmailEnv -> EmailMessage -> IO (Either Text ())
sendLogged env msg = do
  res <- env.sendMessageFn msg
  case res of
    Left err -> env.logWarningFn ("delivery to " <> msg.toAddress <> " failed: " <> err)
    Right () -> pure ()
  pure res

-- ---------------------------------------------------------- HTTP providers

deliverMessage :: Manager -> EmailConfig -> EmailMessage -> IO (Either Text ())
deliverMessage manager cfg msg =
  case cfg.emailProvider of
    EmailProviderLog -> do
      TIO.hPutStrLn stderr $
        T.unlines
          [ "[email:log] ------------------------------------------------",
            "[email:log] To:      " <> msg.toAddress,
            "[email:log] From:    " <> cfg.fromAddress,
            "[email:log] Subject: " <> msg.subject,
            msg.textBody <> "[email:log] ------------------------------------------------"
          ]
      pure (Right ())
    EmailProviderResend -> do
      mKey <- lookupNonEmptyEnv cfg.apiKeyEnv
      case mKey of
        Nothing -> pure (Left ("missing environment variable " <> cfg.apiKeyEnv))
        Just apiKey ->
          postJson
            manager
            cfg.timeoutSeconds
            "https://api.resend.com/emails"
            [(hAuthorization, "Bearer " <> TE.encodeUtf8 apiKey)]
            ( object
                [ "from" .= cfg.fromAddress,
                  "to" .= [msg.toAddress],
                  "subject" .= msg.subject,
                  "text" .= msg.textBody,
                  "html" .= msg.htmlBody
                ]
            )
    EmailProviderPostmark -> do
      mKey <- lookupNonEmptyEnv cfg.apiKeyEnv
      case mKey of
        Nothing -> pure (Left ("missing environment variable " <> cfg.apiKeyEnv))
        Just token ->
          postJson
            manager
            cfg.timeoutSeconds
            "https://api.postmarkapp.com/email"
            [("X-Postmark-Server-Token", TE.encodeUtf8 token)]
            ( object
                [ "From" .= cfg.fromAddress,
                  "To" .= msg.toAddress,
                  "Subject" .= msg.subject,
                  "TextBody" .= msg.textBody,
                  "HtmlBody" .= msg.htmlBody
                ]
            )

postJson ::
  Manager ->
  Int ->
  String ->
  [Header] ->
  Value ->
  IO (Either Text ())
postJson manager timeoutSecs url extraHeaders payload = do
  eReq <- try (parseRequest url) :: IO (Either HttpException Request)
  case eReq of
    Left _ -> pure (Left ("invalid email endpoint URL: " <> T.pack url))
    Right baseReq -> do
      let req =
            baseReq
              { method = "POST",
                requestHeaders =
                  [ (hContentType, "application/json"),
                    (hAccept, "application/json"),
                    (hUserAgent, "wanaka-personal-financial/0.1")
                  ]
                    ++ extraHeaders,
                requestBody = RequestBodyLBS (encode payload),
                responseTimeout = responseTimeoutMicro (max 1 timeoutSecs * 1000000)
              }
      eRes <- try (httpLbs req manager) :: IO (Either HttpException (Response BL.ByteString))
      case eRes of
        Left _ -> pure (Left "network error sending transactional email")
        Right resp ->
          let code = statusCode (responseStatus resp)
           in if code >= 200 && code < 300
                then pure (Right ())
                else
                  let snippet = T.take 240 (TE.decodeUtf8With (\_ _ -> Just '?') (BL.toStrict (responseBody resp)))
                   in pure (Left ("provider returned HTTP " <> T.pack (show code) <> ": " <> snippet))

lookupNonEmptyEnv :: Text -> IO (Maybe Text)
lookupNonEmptyEnv key = do
  val <- lookupEnv (T.unpack key)
  pure $ case val of
    Just s ->
      let t = T.strip (T.pack s)
       in if T.null t then Nothing else Just t
    Nothing -> Nothing

escapeHtml :: Text -> Text
escapeHtml =
  T.concatMap $ \case
    '&' -> "&amp;"
    '<' -> "&lt;"
    '>' -> "&gt;"
    '"' -> "&quot;"
    '\'' -> "&#39;"
    c -> T.singleton c
