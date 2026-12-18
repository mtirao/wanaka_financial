module AccountLifecycleSpec (spec) where

import Data.Aeson (decode, encode)
import Data.Maybe (catMaybes)
import qualified Data.Text as T
import Servant (runHandler)
import Test.Hspec

import AuthController
  ( AuthConfig (..),
    authConfigHandler,
    changePasswordChecks,
    defaultAuthConfig,
    registerChecks,
    resetPasswordChecks,
  )
import AuthDTO
import EmailService
  ( EmailMessage (..),
    EmailProvider (..),
    buildInviteEmail,
    buildPasswordChangedEmail,
    buildPasswordResetEmail,
    buildVerificationEmail,
    parseEmailProvider,
  )
import Validation (emailAddress, passwordField)

spec :: Spec
spec = describe "Account lifecycle (registration, verification, password reset, email)" $ do
  describe "RegistrationMode & EmailProvider parsing" $ do
    it "parses registration modes case-insensitively and defaults to invite" $ do
      parseRegistrationMode "invite" `shouldBe` RegInvite
      parseRegistrationMode "OPEN" `shouldBe` RegOpen
      parseRegistrationMode " closed " `shouldBe` RegClosed
      parseRegistrationMode "unknown" `shouldBe` RegInvite
      decode (encode RegInvite) `shouldBe` Just RegInvite
      decode (encode RegOpen) `shouldBe` Just RegOpen
      decode (encode RegClosed) `shouldBe` Just RegClosed

    it "parses email providers and defaults to log" $ do
      parseEmailProvider "resend" `shouldBe` EmailProviderResend
      parseEmailProvider "POSTMARK" `shouldBe` EmailProviderPostmark
      parseEmailProvider "log" `shouldBe` EmailProviderLog
      parseEmailProvider "" `shouldBe` EmailProviderLog

  describe "Validation.emailAddress & passwordField" $ do
    it "accepts valid email addresses and rejects malformed ones" $ do
      emailAddress "email" "ada@example.com" `shouldBe` Nothing
      emailAddress "email" "  user+tag@sub.domain.co  " `shouldBe` Nothing
      fst <$> emailAddress "email" "not-an-email" `shouldBe` Just "email"
      fst <$> emailAddress "email" "a@b" `shouldBe` Just "email"
      fst <$> emailAddress "email" "a@.com" `shouldBe` Just "email"
      fst <$> emailAddress "email" "a b@example.com" `shouldBe` Just "email"

    it "enforces 8..128 character password length" $ do
      passwordField "password" "12345678" `shouldBe` Nothing
      fst <$> passwordField "password" "short" `shouldBe` Just "password"
      fst <$> passwordField "password" (T.replicate 129 "a") `shouldBe` Just "password"

  describe "AuthController pure checks & config" $ do
    it "requires inviteCode in RegInvite mode and ignores it in RegOpen mode" $ do
      let reqNoInvite = RegisterRequest "ada@example.com" "supersecret123" Nothing Nothing
      map fst (catMaybes (registerChecks RegInvite reqNoInvite)) `shouldBe` ["inviteCode"]
      catMaybes (registerChecks RegOpen reqNoInvite) `shouldBe` []

      let reqWithInvite = reqNoInvite {inviteCode = Just "WNK-ABCD-EFGH"}
      catMaybes (registerChecks RegInvite reqWithInvite) `shouldBe` []

    it "validates resetPasswordChecks and changePasswordChecks" $ do
      map fst (catMaybes (resetPasswordChecks (ResetPasswordRequest "" "123"))) `shouldBe` ["token", "newPassword"]
      catMaybes (resetPasswordChecks (ResetPasswordRequest "tok" "newsecret123")) `shouldBe` []
      map fst (catMaybes (changePasswordChecks (ChangePasswordRequest "" "short"))) `shouldBe` ["currentPassword", "newPassword"]
      catMaybes (changePasswordChecks (ChangePasswordRequest "oldpass123" "newpass123")) `shouldBe` []

    it "returns AuthConfigDTO from authConfigHandler" $ do
      res <- runHandler (authConfigHandler defaultAuthConfig {registrationMode = RegOpen, requireEmailVerification = True})
      res `shouldBe` Right (AuthConfigDTO RegOpen True)

  describe "EmailService templates" $ do
    it "builds verification and reset emails with encoded links and raw fallback tokens" $ do
      let vMsg = buildVerificationEmail "https://app.wanaka.test/" "ada@example.com" "tok+123"
      vMsg.toAddress `shouldBe` "ada@example.com"
      vMsg.textBody `shouldSatisfy` T.isInfixOf "https://app.wanaka.test/verify-email?token=tok%2B123"
      vMsg.textBody `shouldSatisfy` T.isInfixOf "tok+123"

      let rMsg = buildPasswordResetEmail "https://app.wanaka.test" "ada@example.com" "reset_abc"
      rMsg.toAddress `shouldBe` "ada@example.com"
      rMsg.textBody `shouldSatisfy` T.isInfixOf "https://app.wanaka.test/reset-password?token=reset_abc"
      rMsg.htmlBody `shouldSatisfy` T.isInfixOf "/reset-password?token=reset_abc"

      let cMsg = buildPasswordChangedEmail "ada@example.com"
      cMsg.subject `shouldSatisfy` T.isInfixOf "password was changed"

      let iMsg = buildInviteEmail "https://app.wanaka.test/" "friend@example.com" "WNK-ABCD-EFGH" (Just 7)
      iMsg.toAddress `shouldBe` "friend@example.com"
      iMsg.textBody `shouldSatisfy` T.isInfixOf "https://app.wanaka.test/register?invite=WNK-ABCD-EFGH"
      iMsg.textBody `shouldSatisfy` T.isInfixOf "WNK-ABCD-EFGH"
      iMsg.textBody `shouldSatisfy` T.isInfixOf "7 days"
      iMsg.htmlBody `shouldSatisfy` T.isInfixOf "/register?invite=WNK-ABCD-EFGH"
