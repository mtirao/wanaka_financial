package com.mtirao.personalfinancial.ui.profile

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.DeleteForever
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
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
import com.mtirao.personalfinancial.ui.components.SheetHeader
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ChangePasswordSheet(
    sessionStore: SessionStore,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var currentPassword by remember { mutableStateOf("") }
    var newPassword by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var isSaving by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    ModalBottomSheet(
        onDismissRequest = { if (!isSaving) onDismiss() },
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
                icon = Icons.Rounded.Key,
                title = "Change password",
                subtitle = "Changing your password immediately signs out all active sessions across your devices.",
                onDismiss = onDismiss,
                dismissEnabled = !isSaving,
            )

            error?.let { ErrorBanner(message = it) }

            OutlinedTextField(
                value = currentPassword,
                onValueChange = { currentPassword = it; error = null },
                label = { Text("Current password") },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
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
                isLoading = isSaving,
                loadingText = "Updating…",
                onClick = {
                    if (currentPassword.isEmpty()) {
                        error = "Enter your current password."
                        return@BrandButton
                    }
                    if (newPassword.length < 8 || newPassword.length > 128) {
                        error = "New password must be between 8 and 128 characters."
                        return@BrandButton
                    }
                    if (newPassword == currentPassword) {
                        error = "New password must be different from your current password."
                        return@BrandButton
                    }
                    if (newPassword != confirmPassword) {
                        error = "Passwords do not match."
                        return@BrandButton
                    }
                    error = null
                    isSaving = true
                    scope.launch {
                        try {
                            sessionStore.changePassword(currentPassword, newPassword)
                            onDismiss()
                        } catch (e: ApiError) {
                            error = e.errorDescription
                        } catch (t: Throwable) {
                            error = t.localizedMessage ?: "Couldn’t update password."
                        } finally {
                            isSaving = false
                        }
                    }
                },
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DeleteAccountSheet(
    sessionStore: SessionStore,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var password by remember { mutableStateOf("") }
    var confirmationText by remember { mutableStateOf("") }
    var isDeleting by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    val canSubmit = password.isNotEmpty() && confirmationText.trim() == "DELETE" && !isDeleting

    ModalBottomSheet(
        onDismissRequest = { if (!isDeleting) onDismiss() },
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
                icon = Icons.Rounded.DeleteForever,
                title = "Delete account",
                subtitle = "Permanently erases your account and all financial data. This cannot be undone.",
                onDismiss = onDismiss,
                dismissEnabled = !isDeleting,
                accentColor = MaterialTheme.colorScheme.error,
            )

            error?.let { ErrorBanner(message = it) }

            OutlinedTextField(
                value = password,
                onValueChange = { password = it; error = null },
                label = { Text("Current password") },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = confirmationText,
                onValueChange = { confirmationText = it; error = null },
                label = { Text("Type DELETE to confirm") },
                placeholder = { Text("DELETE") },
                singleLine = true,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )

            Button(
                onClick = {
                    if (!canSubmit) return@Button
                    error = null
                    isDeleting = true
                    scope.launch {
                        try {
                            sessionStore.deleteAccount(password)
                            onDismiss()
                        } catch (e: ApiError) {
                            error = e.errorDescription
                        } catch (t: Throwable) {
                            error = t.localizedMessage ?: "Couldn’t delete account."
                        } finally {
                            isDeleting = false
                        }
                    }
                },
                enabled = canSubmit,
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.error,
                    contentColor = MaterialTheme.colorScheme.onError,
                ),
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(if (isDeleting) "Deleting account…" else "Delete account permanently")
            }
        }
    }
}
