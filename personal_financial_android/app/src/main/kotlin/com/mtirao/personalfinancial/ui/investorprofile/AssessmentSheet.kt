package com.mtirao.personalfinancial.ui.investorprofile

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.AssessmentDraft
import com.mtirao.personalfinancial.core.model.ExperienceLevel
import com.mtirao.personalfinancial.core.model.FieldValidationErrors
import com.mtirao.personalfinancial.core.model.InvestorProfile
import com.mtirao.personalfinancial.core.model.MarketDropReaction
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.CurrencyPickerDialog
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.components.SheetHeader
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AssessmentSheet(
    profile: InvestorProfile?,
    defaultCurrency: String,
    sessionStore: SessionStore,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var draft by remember(profile) {
        mutableStateOf(
            if (profile != null) AssessmentDraft.fromProfile(profile)
            else AssessmentDraft(currency = defaultCurrency)
        )
    }
    var errors by remember { mutableStateOf<Map<AssessmentDraft.Field, String>>(emptyMap()) }
    var serverError by remember { mutableStateOf<String?>(null) }
    var isSaving by remember { mutableStateOf(false) }
    var pickingCurrency by remember { mutableStateOf(false) }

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
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            SheetHeader(
                icon = Icons.Rounded.Shield,
                title = if (profile == null) "Investor profile" else "Retake assessment",
                subtitle = "Eight quick questions about your finances and how you feel about risk.",
                onDismiss = onDismiss,
                dismissEnabled = !isSaving,
            )
            serverError?.let { ErrorBanner(message = it) }

            Text("FINANCIAL CAPACITY", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)

            Column {
                OutlinedTextField(
                    value = draft.timeHorizonText,
                    onValueChange = {
                        draft = draft.copy(timeHorizonText = it)
                        errors = errors - AssessmentDraft.Field.TIME_HORIZON_YEARS
                    },
                    label = { Text("Investment time horizon (years, 1–60)") },
                    singleLine = true,
                    isError = AssessmentDraft.Field.TIME_HORIZON_YEARS in errors,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[AssessmentDraft.Field.TIME_HORIZON_YEARS])
            }

            Column {
                OutlinedTextField(
                    value = draft.emergencyFundText,
                    onValueChange = {
                        draft = draft.copy(emergencyFundText = it)
                        errors = errors - AssessmentDraft.Field.EMERGENCY_FUND_MONTHS
                    },
                    label = { Text("Emergency fund (months of expenses, 0–120)") },
                    singleLine = true,
                    isError = AssessmentDraft.Field.EMERGENCY_FUND_MONTHS in errors,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[AssessmentDraft.Field.EMERGENCY_FUND_MONTHS])
            }

            Column {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedTextField(
                        value = draft.investableAmountText,
                        onValueChange = {
                            draft = draft.copy(investableAmountText = it)
                            errors = errors - AssessmentDraft.Field.INVESTABLE_AMOUNT
                        },
                        label = { Text("Investable amount") },
                        singleLine = true,
                        isError = AssessmentDraft.Field.INVESTABLE_AMOUNT in errors,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.weight(1f),
                    )
                    Surface(
                        shape = CircleShape,
                        color = MaterialTheme.colorScheme.surfaceVariant,
                        modifier = Modifier.clickable { pickingCurrency = true },
                    ) {
                        Text(draft.currency, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp))
                    }
                }
                FieldErrorText(errors[AssessmentDraft.Field.INVESTABLE_AMOUNT])
            }

            Column {
                OutlinedTextField(
                    value = draft.monthlyContributionText,
                    onValueChange = {
                        draft = draft.copy(monthlyContributionText = it)
                        errors = errors - AssessmentDraft.Field.MONTHLY_CONTRIBUTION
                    },
                    label = { Text("Monthly contribution (${draft.currency})") },
                    singleLine = true,
                    isError = AssessmentDraft.Field.MONTHLY_CONTRIBUTION in errors,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[AssessmentDraft.Field.MONTHLY_CONTRIBUTION])
            }

            Text("RISK TOLERANCE", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Investing experience", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                ExperienceLevel.entries.forEach { level ->
                    OptionTile(
                        title = level.label,
                        subtitle = level.description,
                        selected = draft.experienceLevel == level,
                        onClick = {
                            draft = draft.copy(experienceLevel = level)
                            errors = errors - AssessmentDraft.Field.EXPERIENCE_LEVEL
                        },
                    )
                }
                FieldErrorText(errors[AssessmentDraft.Field.EXPERIENCE_LEVEL])
            }

            Column {
                OutlinedTextField(
                    value = draft.maxAcceptableLossText,
                    onValueChange = {
                        draft = draft.copy(maxAcceptableLossText = it)
                        errors = errors - AssessmentDraft.Field.MAX_ACCEPTABLE_LOSS_PCT
                    },
                    label = { Text("Maximum acceptable drop in a year (%, 0–100)") },
                    singleLine = true,
                    isError = AssessmentDraft.Field.MAX_ACCEPTABLE_LOSS_PCT in errors,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[AssessmentDraft.Field.MAX_ACCEPTABLE_LOSS_PCT])
            }

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("If the market dropped 20%, you would…", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                MarketDropReaction.entries.forEach { reaction ->
                    OptionTile(
                        title = reaction.label,
                        subtitle = reaction.description,
                        selected = draft.marketDropReaction == reaction,
                        onClick = {
                            draft = draft.copy(marketDropReaction = reaction)
                            errors = errors - AssessmentDraft.Field.MARKET_DROP_REACTION
                        },
                    )
                }
                FieldErrorText(errors[AssessmentDraft.Field.MARKET_DROP_REACTION])
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text("Prefer sustainable / ESG investments", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                    Text("Highlight environmentally and socially responsible funds", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Switch(checked = draft.esgPreference, onCheckedChange = { draft = draft.copy(esgPreference = it) })
            }

            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.Top,
            ) {
                Icon(
                    Icons.Rounded.Info,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(16.dp),
                )
                Text(
                    "This assessment generates general informational guidance based on your answers and does not constitute personal financial, investment, or tax advice.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            BrandButton(
                text = "Save investor profile",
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
                            sessionStore.assessInvestorProfile(res.getOrThrow())
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save assessment."
                        } finally {
                            isSaving = false
                        }
                    }
                },
            )
        }
    }

    if (pickingCurrency) {
        CurrencyPickerDialog(
            title = "Currency",
            selected = draft.currency,
            onSelect = {
                draft = draft.copy(currency = it)
                pickingCurrency = false
            },
            onDismiss = { pickingCurrency = false },
        )
    }
}

@Composable
private fun OptionTile(
    title: String,
    subtitle: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick),
        shape = RoundedCornerShape(12.dp),
        color = if (selected) BrandEmerald.copy(alpha = 0.12f) else MaterialTheme.colorScheme.surfaceVariant,
        border = if (selected) BorderStroke(1.5.dp, BrandEmerald) else null,
    ) {
        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = if (selected) BrandEmerald else MaterialTheme.colorScheme.onSurface)
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
