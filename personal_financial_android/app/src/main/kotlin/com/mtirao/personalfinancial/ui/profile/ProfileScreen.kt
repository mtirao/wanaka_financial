package com.mtirao.personalfinancial.ui.profile

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.Logout
import androidx.compose.material.icons.rounded.DeleteForever
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.MarkEmailRead
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuAnchorType
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.rememberModalBottomSheetState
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mtirao.personalfinancial.core.model.EquityAiProvider
import com.mtirao.personalfinancial.core.model.FieldValidationErrors
import com.mtirao.personalfinancial.core.model.Profile
import com.mtirao.personalfinancial.core.model.ProfileDraft
import com.mtirao.personalfinancial.core.model.SUPPORTED_GENDERS
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.ProfileSaveMode
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.CurrencyPickerDialog
import com.mtirao.personalfinancial.ui.components.EmptyStateView
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.components.LegalDocumentKind
import com.mtirao.personalfinancial.ui.components.LegalDocumentSheet
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.components.SheetHeader
import com.mtirao.personalfinancial.ui.theme.BrandGradient
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProfileScreen(
    sessionStore: SessionStore,
    onBack: (() -> Unit)? = null,
) {
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()
    val context = LocalContext.current

    var isLoading by remember { mutableStateOf(false) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf(false) }
    var pickingCurrency by remember { mutableStateOf(false) }
    var providerMenuExpanded by remember { mutableStateOf(false) }
    var modelMenuExpanded by remember { mutableStateOf(false) }
    var isSavingAi by remember { mutableStateOf(false) }
    var aiError by remember { mutableStateOf<String?>(null) }
    var changingPassword by remember { mutableStateOf(false) }
    var confirmingLogoutAll by remember { mutableStateOf(false) }
    var deletingAccount by remember { mutableStateOf(false) }
    var securityBanner by remember { mutableStateOf<String?>(null) }
    var securityError by remember { mutableStateOf<String?>(null) }
    var resendingVerification by remember { mutableStateOf(false) }
    var isExportingData by remember { mutableStateOf(false) }
    var pendingExportJson by remember { mutableStateOf<String?>(null) }
    var exportBanner by remember { mutableStateOf<String?>(null) }
    var exportError by remember { mutableStateOf<String?>(null) }
    var activeLegalDocument by remember { mutableStateOf<LegalDocumentKind?>(null) }

    val saveExportLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("application/json"),
    ) { uri ->
        val json = pendingExportJson
        pendingExportJson = null
        if (uri != null && json != null) {
            runCatching {
                context.contentResolver.openOutputStream(uri)?.use { stream ->
                    stream.write(json.toByteArray(Charsets.UTF_8))
                } ?: error("Unable to open destination file.")
            }.onSuccess {
                exportError = null
                exportBanner = "Account data exported cleanly."
            }.onFailure { err ->
                exportBanner = null
                exportError = err.localizedMessage ?: "Couldn’t save export file."
            }
        }
    }

    suspend fun refresh() {
        isLoading = true
        try {
            sessionStore.refreshProfile()
            loadError = null
        } catch (e: ApiError) {
            if (!e.isUnauthorized) loadError = e.errorDescription
        } catch (t: Throwable) {
            loadError = t.localizedMessage ?: "Couldn’t load profile."
        } finally {
            isLoading = false
        }
    }

    LaunchedEffect(Unit) {
        if (!sessionState.profileLoaded) refresh()
    }

    val profile = sessionState.profile

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Profile") },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                        }
                    }
                },
                actions = {
                    if (profile != null) {
                        IconButton(onClick = { editing = true }) {
                            Icon(Icons.Rounded.Edit, contentDescription = "Edit profile")
                        }
                    }
                },
            )
        },
    ) { innerPadding ->
        PullToRefreshBox(
            isRefreshing = isLoading && sessionState.profileLoaded,
            onRefresh = { scope.launch { refresh() } },
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
        ) {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                loadError?.let { msg -> item { ErrorBanner(message = msg) } }

                item {
                    SectionCard {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(16.dp),
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(56.dp)
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(BrandGradient),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = Profile.initials(sessionState.displayName).ifEmpty { "U" },
                                    color = Color.White,
                                    fontSize = 22.sp,
                                    fontWeight = FontWeight.Bold,
                                )
                            }
                            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(sessionState.displayName, style = MaterialTheme.typography.titleLarge)
                                val emailText = profile?.email?.ifBlank { null } ?: sessionState.user?.email.orEmpty()
                                if (emailText.isNotEmpty()) {
                                    Text(emailText, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                        }
                    }
                }

                if (isLoading && !sessionState.profileLoaded) {
                    item {
                        Box(modifier = Modifier.fillMaxWidth().padding(36.dp), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator()
                        }
                    }
                } else if (profile == null) {
                    item {
                        EmptyStateView(
                            icon = Icons.Rounded.Person,
                            title = "Complete your profile",
                            description = "Add your name and contact details so your account feels personal.",
                            primaryActionLabel = "Create profile",
                            onPrimaryAction = { editing = true },
                        )
                    }
                } else {
                    item {
                        SectionCard {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Text("Personal details", style = MaterialTheme.typography.titleMedium)
                                DetailRow("First name", profile.firstname)
                                DetailRow("Last name", profile.lastname)
                                DetailRow("Email", profile.email)
                                DetailRow("Cellphone", profile.cellphone)
                                DetailRow("Phone", profile.phone)
                                DetailRow("Gender", profile.gender)
                                DetailRow("Address", profile.address)
                                DetailRow("City", profile.city)
                            }
                        }
                    }
                }

                item {
                    SectionCard(modifier = Modifier.clickable { pickingCurrency = true }) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column {
                                Text("Base currency", style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                                Text("Used for summaries, net worth, and charts", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            Text(
                                sessionState.preferences.baseCurrency,
                                style = MaterialTheme.typography.titleMedium,
                                color = MaterialTheme.colorScheme.primary,
                            )
                        }
                    }
                }

                item {
                    val activeProvider = sessionState.preferences.equityAiProvider
                    val activeModel = sessionState.preferences.equityAiModel
                    SectionCard {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text("Equity AI narrative", style = MaterialTheme.typography.titleMedium)
                                    Text(
                                        activeProvider.detail,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                if (isSavingAi) {
                                    CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                                }
                            }

                            aiError?.let { msg -> ErrorBanner(message = msg) }

                            ExposedDropdownMenuBox(
                                expanded = providerMenuExpanded,
                                onExpandedChange = { if (!isSavingAi) providerMenuExpanded = !providerMenuExpanded },
                            ) {
                                OutlinedTextField(
                                    value = activeProvider.label,
                                    onValueChange = {},
                                    readOnly = true,
                                    enabled = !isSavingAi,
                                    label = { Text("Provider") },
                                    trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = providerMenuExpanded) },
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .menuAnchor(MenuAnchorType.PrimaryNotEditable),
                                )
                                ExposedDropdownMenu(
                                    expanded = providerMenuExpanded,
                                    onDismissRequest = { providerMenuExpanded = false },
                                ) {
                                    EquityAiProvider.entries.forEach { provider ->
                                        DropdownMenuItem(
                                            text = { Text(provider.label) },
                                            onClick = {
                                                providerMenuExpanded = false
                                                if (provider != activeProvider) {
                                                    isSavingAi = true
                                                    aiError = null
                                                    scope.launch {
                                                        try {
                                                            sessionStore.setEquityAi(provider = provider, model = null)
                                                        } catch (e: ApiError) {
                                                            aiError = e.errorDescription
                                                        } catch (t: Throwable) {
                                                            aiError = t.localizedMessage ?: "Couldn’t update AI engine."
                                                        } finally {
                                                            isSavingAi = false
                                                        }
                                                    }
                                                }
                                            },
                                        )
                                    }
                                }
                            }

                            ExposedDropdownMenuBox(
                                expanded = modelMenuExpanded,
                                onExpandedChange = { if (!isSavingAi) modelMenuExpanded = !modelMenuExpanded },
                            ) {
                                val modelLabel = activeModel ?: "Server default (${activeProvider.defaultModel})"
                                OutlinedTextField(
                                    value = modelLabel,
                                    onValueChange = {},
                                    readOnly = true,
                                    enabled = !isSavingAi,
                                    label = { Text("Model") },
                                    trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = modelMenuExpanded) },
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .menuAnchor(MenuAnchorType.PrimaryNotEditable),
                                )
                                ExposedDropdownMenu(
                                    expanded = modelMenuExpanded,
                                    onDismissRequest = { modelMenuExpanded = false },
                                ) {
                                    DropdownMenuItem(
                                        text = { Text("Server default (${activeProvider.defaultModel})") },
                                        onClick = {
                                            modelMenuExpanded = false
                                            if (activeModel != null) {
                                                isSavingAi = true
                                                aiError = null
                                                scope.launch {
                                                    try {
                                                        sessionStore.setEquityAi(provider = activeProvider, model = null)
                                                    } catch (e: ApiError) {
                                                        aiError = e.errorDescription
                                                    } catch (t: Throwable) {
                                                        aiError = t.localizedMessage ?: "Couldn’t update AI model."
                                                    } finally {
                                                        isSavingAi = false
                                                    }
                                                }
                                            }
                                        },
                                    )
                                    activeProvider.availableModels.forEach { model ->
                                        DropdownMenuItem(
                                            text = { Text(model) },
                                            onClick = {
                                                modelMenuExpanded = false
                                                if (model != activeModel) {
                                                    isSavingAi = true
                                                    aiError = null
                                                    scope.launch {
                                                        try {
                                                            sessionStore.setEquityAi(provider = activeProvider, model = model)
                                                        } catch (e: ApiError) {
                                                            aiError = e.errorDescription
                                                        } catch (t: Throwable) {
                                                            aiError = t.localizedMessage ?: "Couldn’t update AI model."
                                                        } finally {
                                                            isSavingAi = false
                                                        }
                                                    }
                                                }
                                            },
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                item {
                    SectionCard {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Text("Security & account", style = MaterialTheme.typography.titleMedium)

                            val emailVerified = sessionState.user?.emailVerified ?: true
                            DetailRow("Email verification", if (emailVerified) "Verified" else "Not verified")

                            securityBanner?.let { msg ->
                                Text(msg, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
                            }
                            securityError?.let { msg -> ErrorBanner(message = msg) }

                            if (!emailVerified) {
                                OutlinedButton(
                                    onClick = {
                                        resendingVerification = true
                                        securityBanner = null
                                        securityError = null
                                        scope.launch {
                                            try {
                                                sessionStore.resendVerification()
                                                securityBanner = "Verification email sent. Check your inbox."
                                            } catch (e: ApiError) {
                                                securityError = e.errorDescription
                                            } catch (t: Throwable) {
                                                securityError = t.localizedMessage ?: "Couldn’t send verification email."
                                            } finally {
                                                resendingVerification = false
                                            }
                                        }
                                    },
                                    enabled = !resendingVerification,
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Icon(Icons.Rounded.MarkEmailRead, contentDescription = null)
                                    Text(if (resendingVerification) " Sending…" else " Resend verification email")
                                }
                            }

                            OutlinedButton(
                                onClick = { changingPassword = true },
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Icon(Icons.Rounded.Key, contentDescription = null)
                                Text(" Change password")
                            }

                            OutlinedButton(
                                onClick = { confirmingLogoutAll = true },
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Icon(Icons.Rounded.Devices, contentDescription = null)
                                Text(" Sign out everywhere")
                            }

                            OutlinedButton(
                                onClick = { scope.launch { sessionStore.logout() } },
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Icon(Icons.AutoMirrored.Rounded.Logout, contentDescription = null, tint = MaterialTheme.colorScheme.error)
                                Text(" Sign out", color = MaterialTheme.colorScheme.error)
                            }

                            HorizontalDivider()

                            Text("Data & privacy", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)

                            exportBanner?.let { msg ->
                                Text(msg, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
                            }
                            exportError?.let { msg -> ErrorBanner(message = msg) }

                            OutlinedButton(
                                onClick = {
                                    isExportingData = true
                                    exportBanner = null
                                    exportError = null
                                    scope.launch {
                                        try {
                                            val archive = sessionStore.exportAccountData()
                                            pendingExportJson = archive.json
                                            saveExportLauncher.launch(archive.filename)
                                        } catch (e: ApiError) {
                                            exportError = e.errorDescription
                                        } catch (t: Throwable) {
                                            exportError = t.localizedMessage ?: "Couldn’t export account data."
                                        } finally {
                                            isExportingData = false
                                        }
                                    }
                                },
                                enabled = !isExportingData,
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Icon(Icons.Rounded.Download, contentDescription = null)
                                Text(if (isExportingData) " Preparing export…" else " Export my data (JSON)")
                            }

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                OutlinedButton(
                                    onClick = { activeLegalDocument = LegalDocumentKind.PRIVACY_POLICY },
                                    modifier = Modifier.weight(1f),
                                ) {
                                    Icon(Icons.Rounded.VerifiedUser, contentDescription = null)
                                    Text(" Privacy")
                                }
                                OutlinedButton(
                                    onClick = { activeLegalDocument = LegalDocumentKind.TERMS_OF_SERVICE },
                                    modifier = Modifier.weight(1f),
                                ) {
                                    Icon(Icons.Rounded.Description, contentDescription = null)
                                    Text(" Terms")
                                }
                            }

                            HorizontalDivider()

                            OutlinedButton(
                                onClick = { deletingAccount = true },
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Icon(Icons.Rounded.DeleteForever, contentDescription = null, tint = MaterialTheme.colorScheme.error)
                                Text(" Delete account permanently", color = MaterialTheme.colorScheme.error)
                            }
                        }
                    }
                }
            }
        }
    }

    if (editing) {
        ProfileEditorSheet(
            profile = profile,
            initialEmail = sessionState.user?.email.orEmpty(),
            sessionStore = sessionStore,
            onDismiss = { editing = false },
        )
    }

    if (pickingCurrency) {
        CurrencyPickerDialog(
            title = "Base currency",
            selected = sessionState.preferences.baseCurrency,
            onSelect = { code ->
                pickingCurrency = false
                scope.launch { runCatching { sessionStore.setBaseCurrency(code) } }
            },
            onDismiss = { pickingCurrency = false },
        )
    }

    if (changingPassword) {
        ChangePasswordSheet(
            sessionStore = sessionStore,
            onDismiss = { changingPassword = false },
        )
    }

    if (deletingAccount) {
        DeleteAccountSheet(
            sessionStore = sessionStore,
            onDismiss = { deletingAccount = false },
        )
    }

    activeLegalDocument?.let { doc ->
        LegalDocumentSheet(
            kind = doc,
            onDismiss = { activeLegalDocument = null },
        )
    }

    if (confirmingLogoutAll) {
        AlertDialog(
            onDismissRequest = { confirmingLogoutAll = false },
            title = { Text("Sign out everywhere?") },
            text = {
                Text("This immediately signs you out of every phone, tablet, computer, and browser where your account is active.")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmingLogoutAll = false
                        securityError = null
                        scope.launch {
                            try {
                                sessionStore.logoutAll()
                            } catch (e: ApiError) {
                                securityError = e.errorDescription
                            } catch (t: Throwable) {
                                securityError = t.localizedMessage ?: "Couldn’t sign out everywhere."
                            }
                        }
                    },
                ) {
                    Text("Sign out all devices", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmingLogoutAll = false }) {
                    Text("Cancel")
                }
            },
        )
    }
}

@Composable
private fun DetailRow(label: String, value: String) {
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(label, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value.ifBlank { "—" }, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProfileEditorSheet(
    profile: Profile?,
    initialEmail: String,
    sessionStore: SessionStore,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var draft by remember(profile) { mutableStateOf(ProfileDraft.fromProfile(profile, initialEmail)) }
    var errors by remember { mutableStateOf<Map<ProfileDraft.Field, String>>(emptyMap()) }
    var serverError by remember { mutableStateOf<String?>(null) }
    var isSaving by remember { mutableStateOf(false) }
    var genderMenuOpen by remember { mutableStateOf(false) }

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
                icon = Icons.Rounded.Person,
                title = if (profile == null) "Create profile" else "Edit profile",
                subtitle = "Update your name and personal contact details.",
                onDismiss = onDismiss,
                dismissEnabled = !isSaving,
            )
            serverError?.let { ErrorBanner(message = it) }

            ProfileField("First name", draft.firstname, errors[ProfileDraft.Field.FIRSTNAME]) {
                draft = draft.copy(firstname = it)
                errors = errors - ProfileDraft.Field.FIRSTNAME
            }
            ProfileField("Last name", draft.lastname, errors[ProfileDraft.Field.LASTNAME]) {
                draft = draft.copy(lastname = it)
                errors = errors - ProfileDraft.Field.LASTNAME
            }
            ProfileField("Email", draft.email, errors[ProfileDraft.Field.EMAIL], KeyboardType.Email) {
                draft = draft.copy(email = it)
                errors = errors - ProfileDraft.Field.EMAIL
            }
            ProfileField("Cellphone", draft.cellphone, errors[ProfileDraft.Field.CELLPHONE], KeyboardType.Phone) {
                draft = draft.copy(cellphone = it)
                errors = errors - ProfileDraft.Field.CELLPHONE
            }
            ProfileField("Phone", draft.phone, errors[ProfileDraft.Field.PHONE], KeyboardType.Phone) {
                draft = draft.copy(phone = it)
                errors = errors - ProfileDraft.Field.PHONE
            }

            ExposedDropdownMenuBox(expanded = genderMenuOpen, onExpandedChange = { genderMenuOpen = it }) {
                OutlinedTextField(
                    value = draft.gender,
                    onValueChange = { draft = draft.copy(gender = it) },
                    label = { Text("Gender") },
                    readOnly = true,
                    trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = genderMenuOpen) },
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .menuAnchor(MenuAnchorType.PrimaryNotEditable),
                )
                ExposedDropdownMenu(expanded = genderMenuOpen, onDismissRequest = { genderMenuOpen = false }) {
                    SUPPORTED_GENDERS.forEach { option ->
                        DropdownMenuItem(
                            text = { Text(option) },
                            onClick = {
                                draft = draft.copy(gender = option)
                                genderMenuOpen = false
                            },
                        )
                    }
                }
            }

            ProfileField("Address", draft.address, errors[ProfileDraft.Field.ADDRESS]) {
                draft = draft.copy(address = it)
                errors = errors - ProfileDraft.Field.ADDRESS
            }
            ProfileField("City", draft.city, errors[ProfileDraft.Field.CITY]) {
                draft = draft.copy(city = it)
                errors = errors - ProfileDraft.Field.CITY
            }

            BrandButton(
                text = "Save profile",
                isLoading = isSaving,
                onClick = {
                    val res = draft.validate()
                    res.onFailure { err ->
                        errors = (err as? FieldValidationErrors)?.typedFields() ?: emptyMap()
                        return@BrandButton
                    }
                    errors = emptyMap()
                    serverError = null
                    isSaving = true
                    scope.launch {
                        try {
                            val mode = if (profile == null) ProfileSaveMode.CREATE else ProfileSaveMode.UPDATE
                            sessionStore.saveProfile(res.getOrThrow(), mode)
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save profile."
                        } finally {
                            isSaving = false
                        }
                    }
                },
            )
        }
    }
}

@Composable
private fun ProfileField(
    label: String,
    value: String,
    error: String?,
    keyboardType: KeyboardType = KeyboardType.Text,
    onValueChange: (String) -> Unit,
) {
    Column {
        OutlinedTextField(
            value = value,
            onValueChange = onValueChange,
            label = { Text(label) },
            singleLine = true,
            isError = error != null,
            keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth(),
        )
        FieldErrorText(error)
    }
}
