package com.mtirao.personalfinancial.ui.auth

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.TrendingUp
import androidx.compose.material.icons.rounded.Dns
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.BuildConfig
import com.mtirao.personalfinancial.core.model.AuthConfig
import com.mtirao.personalfinancial.core.model.LoginCredentials
import com.mtirao.personalfinancial.core.model.RegistrationMode
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.components.LegalDocumentKind
import com.mtirao.personalfinancial.ui.components.LegalDocumentSheet
import com.mtirao.personalfinancial.ui.theme.BrandGradient
import kotlinx.coroutines.launch
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

@Composable
fun LoginScreen(sessionStore: SessionStore) {
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()
    val focusManager = LocalFocusManager.current

    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var rememberMe by remember { mutableStateOf(true) }
    var showPassword by remember { mutableStateOf(false) }
    var usernameError by remember { mutableStateOf<String?>(null) }
    var passwordError by remember { mutableStateOf<String?>(null) }
    var submitError by remember { mutableStateOf<String?>(null) }
    var isSigningIn by remember { mutableStateOf(false) }
    var editingServer by remember { mutableStateOf(false) }
    var showingRegister by remember { mutableStateOf(false) }
    var showingForgotPassword by remember { mutableStateOf(false) }
    var activeLegalDocument by remember { mutableStateOf<LegalDocumentKind?>(null) }
    var authConfig by remember { mutableStateOf<AuthConfig?>(null) }

    LaunchedEffect(sessionState.serverUrl) {
        authConfig = runCatching { sessionStore.api.authConfig() }.getOrNull()
    }

    fun attemptSignIn() {
        val trimmed = username.trim()
        usernameError = if (trimmed.isEmpty()) "Enter your email or username" else null
        passwordError = if (password.isEmpty()) "Password is required" else null
        if (usernameError != null || passwordError != null || isSigningIn) return

        submitError = null
        isSigningIn = true
        scope.launch {
            try {
                sessionStore.login(LoginCredentials(trimmed, password, rememberMe))
            } catch (e: ApiError) {
                submitError = e.errorDescription
            } catch (t: Throwable) {
                submitError = t.localizedMessage ?: "Unable to sign in right now."
            } finally {
                isSigningIn = false
            }
        }
    }

    val hostDisplay = remember(sessionState.serverUrl) {
        val parsed = sessionState.serverUrl.toHttpUrlOrNull()
        if (parsed != null) {
            val defaultPort = (parsed.scheme == "https" && parsed.port == 443) || (parsed.scheme == "http" && parsed.port == 80)
            if (defaultPort) parsed.host else "${parsed.host}:${parsed.port}"
        } else {
            sessionState.serverUrl
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .imePadding(),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = 480.dp)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp, vertical = 32.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            Spacer(Modifier.height(12.dp))

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(
                    modifier = Modifier
                        .size(48.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(BrandGradient),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.TrendingUp,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(26.dp),
                    )
                }
                Text("Personal Financial", style = MaterialTheme.typography.titleLarge)
            }

            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Welcome back", style = MaterialTheme.typography.headlineMedium)
                Text(
                    "Sign in to keep track of your money.",
                    style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            val bannerMessage = submitError ?: sessionState.notice
            if (bannerMessage != null) {
                ErrorBanner(message = bannerMessage)
            }

            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Column {
                    Text("Email or username", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                    Spacer(Modifier.height(6.dp))
                    OutlinedTextField(
                        value = username,
                        onValueChange = {
                            username = it
                            usernameError = null
                        },
                        placeholder = { Text("you@example.com") },
                        singleLine = true,
                        isError = usernameError != null,
                        keyboardOptions = KeyboardOptions(
                            keyboardType = KeyboardType.Email,
                            imeAction = ImeAction.Next,
                        ),
                        keyboardActions = KeyboardActions(onNext = { focusManager.moveFocus(FocusDirection.Down) }),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    FieldErrorText(usernameError)
                }

                Column {
                    Text("Password", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                    Spacer(Modifier.height(6.dp))
                    OutlinedTextField(
                        value = password,
                        onValueChange = {
                            password = it
                            passwordError = null
                        },
                        placeholder = { Text("Password") },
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
                        keyboardOptions = KeyboardOptions(
                            keyboardType = KeyboardType.Password,
                            imeAction = ImeAction.Done,
                        ),
                        keyboardActions = KeyboardActions(onDone = { attemptSignIn() }),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    FieldErrorText(passwordError)
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text("Keep me signed in", style = MaterialTheme.typography.bodyMedium)
                    Switch(checked = rememberMe, onCheckedChange = { rememberMe = it })
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TextButton(onClick = { showingForgotPassword = true }) {
                        Text("Forgot password?")
                    }
                    if ((authConfig?.registrationMode ?: RegistrationMode.INVITE) != RegistrationMode.CLOSED) {
                        TextButton(onClick = { showingRegister = true }) {
                            Text("Create account")
                        }
                    }
                }
            }

            BrandButton(
                text = "Sign in",
                onClick = ::attemptSignIn,
                isLoading = isSigningIn,
                loadingText = "Signing in…",
            )

            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Icon(
                        imageVector = Icons.Rounded.VerifiedUser,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(16.dp),
                    )
                    Text(
                        "Your session is protected with secure, httpOnly cookies.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }

                if (BuildConfig.DEBUG) {
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable { editingServer = true }
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Dns,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(16.dp),
                        )
                        Text(
                            "Server: $hostDisplay",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.primary,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    TextButton(onClick = { activeLegalDocument = LegalDocumentKind.PRIVACY_POLICY }) {
                        Text("Privacy Policy", style = MaterialTheme.typography.bodySmall)
                    }
                    Text("·", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    TextButton(onClick = { activeLegalDocument = LegalDocumentKind.TERMS_OF_SERVICE }) {
                        Text("Terms of Service", style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
        }
    }

    if (BuildConfig.DEBUG && editingServer) {
        ServerSettingsSheet(
            currentUrl = sessionState.serverUrl,
            defaultUrl = sessionStore.preferencesStore.defaultServerUrl,
            onSave = { newUrl ->
                editingServer = false
                scope.launch { sessionStore.setServerUrl(newUrl) }
            },
            onDismiss = { editingServer = false },
        )
    }

    if (showingRegister) {
        RegisterSheet(
            mode = authConfig?.registrationMode ?: RegistrationMode.INVITE,
            sessionStore = sessionStore,
            onDismiss = { showingRegister = false },
        )
    }

    if (showingForgotPassword) {
        ForgotPasswordSheet(
            sessionStore = sessionStore,
            onDismiss = { showingForgotPassword = false },
        )
    }

    activeLegalDocument?.let { doc ->
        LegalDocumentSheet(
            kind = doc,
            onDismiss = { activeLegalDocument = null },
        )
    }
}
