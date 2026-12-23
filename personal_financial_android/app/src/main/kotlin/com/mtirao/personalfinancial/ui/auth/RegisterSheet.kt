package com.mtirao.personalfinancial.ui.auth

import androidx.compose.foundation.clickable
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
import androidx.compose.material.icons.rounded.PersonAdd
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.RegisterInput
import com.mtirao.personalfinancial.core.model.RegistrationMode
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.components.LegalDocumentKind
import com.mtirao.personalfinancial.ui.components.LegalDocumentSheet
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.components.SheetHeader
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RegisterSheet(
    mode: RegistrationMode,
    sessionStore: SessionStore,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var inviteCode by remember { mutableStateOf("") }
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var rememberMe by remember { mutableStateOf(true) }
    var showPassword by remember { mutableStateOf(false) }

    var inviteError by remember { mutableStateOf<String?>(null) }
    var emailError by remember { mutableStateOf<String?>(null) }
    var passwordError by remember { mutableStateOf<String?>(null) }
    var confirmError by remember { mutableStateOf<String?>(null) }
    var submitError by remember { mutableStateOf<String?>(null) }
    var isSubmitting by remember { mutableStateOf(false) }
    var pendingEmail by remember { mutableStateOf<String?>(null) }
    var activeLegalDocument by remember { mutableStateOf<LegalDocumentKind?>(null) }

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
                icon = Icons.Rounded.PersonAdd,
                title = "Create account",
                subtitle = if (mode == RegistrationMode.INVITE) {
                    "Enter your beta invite code and email to get started."
                } else {
                    "Start tracking your net worth, assets, and spending."
                },
                onDismiss = onDismiss,
                dismissEnabled = !isSubmitting,
            )

            if (pendingEmail != null) {
                SectionCard {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Check your inbox", style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
                        Text(
                            "We sent a verification link to $pendingEmail. Open it within 24 hours, then sign in with your new credentials.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                BrandButton(text = "Back to sign in", onClick = onDismiss)
            } else {
                Text(
                    if (mode == RegistrationMode.INVITE) {
                        "Enter your beta invite code and email to create your account."
                    } else {
                        "Start tracking your net worth, assets, and spending."
                    },
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )

                submitError?.let { ErrorBanner(message = it) }

                if (mode == RegistrationMode.INVITE) {
                    Column {
                        OutlinedTextField(
                            value = inviteCode,
                            onValueChange = {
                                inviteCode = it
                                inviteError = null
                            },
                            label = { Text("Invite code") },
                            placeholder = { Text("WNK-XXXX-XXXX") },
                            singleLine = true,
                            isError = inviteError != null,
                            shape = RoundedCornerShape(12.dp),
                            modifier = Modifier.fillMaxWidth(),
                        )
                        FieldErrorText(inviteError)
                    }
                }

                Column {
                    OutlinedTextField(
                        value = email,
                        onValueChange = {
                            email = it
                            emailError = null
                        },
                        label = { Text("Email") },
                        placeholder = { Text("you@example.com") },
                        singleLine = true,
                        isError = emailError != null,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    FieldErrorText(emailError)
                }

                Column {
                    OutlinedTextField(
                        value = password,
                        onValueChange = {
                            password = it
                            passwordError = null
                        },
                        label = { Text("Password") },
                        placeholder = { Text("At least 8 characters") },
                        singleLine = true,
                        isError = passwordError != null,
                        visualTransformation = if (showPassword) VisualTransformation.None else PasswordVisualTransformation(),
                        trailingIcon = {
                            IconButton(onClick = { showPassword = !showPassword }) {
                                Icon(
                                    imageVector = if (showPassword) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                                    contentDescription = if (showPassword) "Hide password" else "Show password",
                                )
                            }
                        },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    FieldErrorText(passwordError)
                }

                Column {
                    OutlinedTextField(
                        value = confirmPassword,
                        onValueChange = {
                            confirmPassword = it
                            confirmError = null
                        },
                        label = { Text("Confirm password") },
                        singleLine = true,
                        isError = confirmError != null,
                        visualTransformation = if (showPassword) VisualTransformation.None else PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    FieldErrorText(confirmError)
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text("Keep me signed in", style = MaterialTheme.typography.bodyMedium)
                    Switch(checked = rememberMe, onCheckedChange = { rememberMe = it })
                }

                BrandButton(
                    text = "Create account",
                    isLoading = isSubmitting,
                    loadingText = "Creating account…",
                    onClick = {
                        val trimmedEmail = email.trim()
                        val trimmedInvite = inviteCode.trim()
                        inviteError = if (mode == RegistrationMode.INVITE && trimmedInvite.isEmpty()) "An invite code is required" else null
                        emailError = if (!trimmedEmail.contains("@") || !trimmedEmail.contains(".")) "Enter a valid email address" else null
                        passwordError = if (password.length < 8 || password.length > 128) "Must be between 8 and 128 characters" else null
                        confirmError = if (confirmPassword != password) "Passwords do not match" else null
                        if (inviteError != null || emailError != null || passwordError != null || confirmError != null) return@BrandButton

                        submitError = null
                        isSubmitting = true
                        scope.launch {
                            try {
                                val result = sessionStore.register(
                                    RegisterInput(
                                        email = trimmedEmail,
                                        password = password,
                                        inviteCode = if (mode == RegistrationMode.INVITE) trimmedInvite else null,
                                        rememberMe = rememberMe,
                                    )
                                )
                                if (result.signedIn) {
                                    onDismiss()
                                } else {
                                    pendingEmail = result.user.email.ifEmpty { trimmedEmail }
                                }
                            } catch (e: ApiError) {
                                submitError = e.errorDescription
                            } catch (t: Throwable) {
                                submitError = t.localizedMessage ?: "Couldn’t create account."
                            } finally {
                                isSubmitting = false
                            }
                        }
                    },
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        "By creating an account you agree to our ",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Text(
                        "Terms",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.clickable { activeLegalDocument = LegalDocumentKind.TERMS_OF_SERVICE },
                    )
                    Text(
                        " & ",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Text(
                        "Privacy Policy",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.clickable { activeLegalDocument = LegalDocumentKind.PRIVACY_POLICY },
                    )
                }
            }
        }
    }

    activeLegalDocument?.let { doc ->
        LegalDocumentSheet(
            kind = doc,
            onDismiss = { activeLegalDocument = null },
        )
    }
}
