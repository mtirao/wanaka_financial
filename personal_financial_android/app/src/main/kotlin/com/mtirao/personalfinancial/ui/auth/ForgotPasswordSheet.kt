package com.mtirao.personalfinancial.ui.auth

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.LockReset
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.components.SheetHeader
import kotlinx.coroutines.launch

private enum class ResetStep { REQUEST, RESET }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ForgotPasswordSheet(
    sessionStore: SessionStore,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf(ResetStep.REQUEST) }
    var email by remember { mutableStateOf("") }
    var token by remember { mutableStateOf("") }
    var newPassword by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var isSubmitting by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var successMessage by remember { mutableStateOf<String?>(null) }

    ModalBottomSheet(
        onDismissRequest = { if (!isSubmitting) onDismiss() },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            SheetHeader(
                icon = Icons.Rounded.LockReset,
                title = "Reset password",
                subtitle = "Request a reset link by email or enter an existing reset token.",
                onDismiss = onDismiss,
                dismissEnabled = !isSubmitting,
            )

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(
                    selected = step == ResetStep.REQUEST,
                    onClick = {
                        step = ResetStep.REQUEST
                        error = null
                        successMessage = null
                    },
                    label = { Text("Send link") },
                )
                FilterChip(
                    selected = step == ResetStep.RESET,
                    onClick = {
                        step = ResetStep.RESET
                        error = null
                        successMessage = null
                    },
                    label = { Text("Enter token") },
                )
            }

            error?.let { ErrorBanner(message = it) }
            successMessage?.let { msg ->
                SectionCard {
                    Text(msg, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.primary)
                }
            }

            if (step == ResetStep.REQUEST) {
                Text(
                    "Enter your email address and we’ll send a single-use password reset link valid for 1 hour.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                OutlinedTextField(
                    value = email,
                    onValueChange = { email = it; error = null },
                    label = { Text("Email address") },
                    placeholder = { Text("you@example.com") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                BrandButton(
                    text = "Send reset email",
                    isLoading = isSubmitting,
                    loadingText = "Sending…",
                    onClick = {
                        val trimmed = email.trim()
                        if (!trimmed.contains("@") || !trimmed.contains(".")) {
                            error = "Enter a valid email address."
                            return@BrandButton
                        }
                        error = null
                        successMessage = null
                        isSubmitting = true
                        scope.launch {
                            try {
                                sessionStore.api.forgotPassword(trimmed)
                                successMessage =
                                    "If an account exists for $trimmed, a reset email has been sent. Switch to “Enter token” once you have it."
                            } catch (e: ApiError) {
                                error = e.errorDescription
                            } catch (t: Throwable) {
                                error = t.localizedMessage ?: "Couldn’t send reset email."
                            } finally {
                                isSubmitting = false
                            }
                        }
                    },
                )
            } else {
                Text(
                    "Paste the single-use token from your reset email and pick a new password. All active sessions will be signed out.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                OutlinedTextField(
                    value = token,
                    onValueChange = { token = it; error = null },
                    label = { Text("Reset token") },
                    singleLine = true,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = newPassword,
                    onValueChange = { newPassword = it; error = null },
                    label = { Text("New password") },
                    placeholder = { Text("At least 8 characters") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = confirmPassword,
                    onValueChange = { confirmPassword = it; error = null },
                    label = { Text("Confirm new password") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                BrandButton(
                    text = "Update password",
                    isLoading = isSubmitting,
                    loadingText = "Updating…",
                    onClick = {
                        val trimmedToken = token.trim()
                        if (trimmedToken.isEmpty()) {
                            error = "Paste the reset token from your email."
                            return@BrandButton
                        }
                        if (newPassword.length < 8 || newPassword.length > 128) {
                            error = "Password must be between 8 and 128 characters."
                            return@BrandButton
                        }
                        if (newPassword != confirmPassword) {
                            error = "Passwords do not match."
                            return@BrandButton
                        }
                        error = null
                        isSubmitting = true
                        scope.launch {
                            try {
                                sessionStore.api.resetPassword(trimmedToken, newPassword)
                                sessionStore.setNotice("Your password has been updated. Please sign in with your new password.")
                                onDismiss()
                            } catch (e: ApiError) {
                                error = e.errorDescription
                            } catch (t: Throwable) {
                                error = t.localizedMessage ?: "Couldn’t reset password."
                            } finally {
                                isSubmitting = false
                            }
                        }
                    },
                )
            }
        }
    }
}
