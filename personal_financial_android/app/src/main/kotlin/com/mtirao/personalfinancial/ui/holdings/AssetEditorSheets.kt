package com.mtirao.personalfinancial.ui.holdings

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.TrendingUp
import androidx.compose.material.icons.rounded.CalendarToday
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.Asset
import com.mtirao.personalfinancial.core.model.AssetCategory
import com.mtirao.personalfinancial.core.model.AssetKind
import com.mtirao.personalfinancial.core.model.CalendarDay
import com.mtirao.personalfinancial.core.model.CreateAssetDraft
import com.mtirao.personalfinancial.core.model.ExpenseDraft
import com.mtirao.personalfinancial.core.model.FieldValidationErrors
import com.mtirao.personalfinancial.core.model.UpdateAssetDraft
import com.mtirao.personalfinancial.core.model.Valuation
import com.mtirao.personalfinancial.core.model.ValuationDraft
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.data.SyncService
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.CurrencyPickerDialog
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.components.SheetHeader
import com.mtirao.personalfinancial.ui.components.icon
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.mediumDate
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CreateAssetSheet(
    kind: AssetKind,
    defaultCurrency: String,
    sessionStore: SessionStore,
    syncService: SyncService,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var draft by remember { mutableStateOf(CreateAssetDraft(kind = kind, currency = defaultCurrency)) }
    var errors by remember { mutableStateOf<Map<CreateAssetDraft.Field, String>>(emptyMap()) }
    var serverError by remember { mutableStateOf<String?>(null) }
    var isSaving by remember { mutableStateOf(false) }
    var pickingCurrency by remember { mutableStateOf(false) }
    var pickingDate by remember { mutableStateOf(false) }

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
                icon = draft.category.icon(),
                title = "Add ${kind.singular}",
                subtitle = kind.createDescription,
                onDismiss = onDismiss,
                dismissEnabled = !isSaving,
            )

            serverError?.let { ErrorBanner(message = it) }

            AssetCategoryGrid(
                kind = kind,
                selected = draft.category,
                onSelect = { draft = draft.copy(category = it) },
            )

            Column {
                OutlinedTextField(
                    value = draft.name,
                    onValueChange = {
                        draft = draft.copy(name = it)
                        errors = errors - CreateAssetDraft.Field.NAME
                    },
                    label = { Text(if (draft.category == AssetCategory.EQUITY) "Ticker or stock name" else "Name") },
                    placeholder = { Text(if (draft.category == AssetCategory.EQUITY) "e.g. AAPL, MSFT" else kind.namePlaceholder) },
                    singleLine = true,
                    isError = CreateAssetDraft.Field.NAME in errors,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[CreateAssetDraft.Field.NAME])
            }

            if (draft.category == AssetCategory.EQUITY) {
                Column {
                    OutlinedTextField(
                        value = draft.quantityText,
                        onValueChange = {
                            draft = draft.copy(quantityText = it)
                            errors = errors - CreateAssetDraft.Field.QUANTITY
                        },
                        label = { Text("Shares / quantity (optional)") },
                        placeholder = { Text("e.g. 10 or 2.5") },
                        singleLine = true,
                        isError = CreateAssetDraft.Field.QUANTITY in errors,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    FieldErrorText(errors[CreateAssetDraft.Field.QUANTITY])
                }
            }

            Column {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedTextField(
                        value = draft.valueText,
                        onValueChange = {
                            draft = draft.copy(valueText = it)
                            errors = errors - CreateAssetDraft.Field.VALUE
                        },
                        label = {
                            Text(
                                if (draft.category == AssetCategory.EQUITY && draft.quantityText.isNotBlank()) {
                                    "Price per share"
                                } else {
                                    "Current ${kind.valueNoun}"
                                },
                            )
                        },
                        singleLine = true,
                        isError = CreateAssetDraft.Field.VALUE in errors,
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
                FieldErrorText(errors[CreateAssetDraft.Field.VALUE])
            }

            DateRowButton(
                label = "Valuation date",
                date = draft.valuedAt,
                error = errors[CreateAssetDraft.Field.VALUED_AT],
                onClick = { pickingDate = true },
            )

            Column {
                OutlinedTextField(
                    value = draft.notes,
                    onValueChange = {
                        draft = draft.copy(notes = it)
                        errors = errors - CreateAssetDraft.Field.NOTES
                    },
                    label = { Text("Notes (optional)") },
                    placeholder = { Text(kind.notesPlaceholder) },
                    minLines = 2,
                    isError = CreateAssetDraft.Field.NOTES in errors,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[CreateAssetDraft.Field.NOTES])
            }

            BrandButton(
                text = "Save ${kind.singular}",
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
                            sessionStore.run { it.createAsset(res.getOrThrow()) }
                            syncService.notifyHoldingsChanged()
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save ${kind.singular}."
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

    if (pickingDate) {
        SimpleDatePickerDialog(
            initial = draft.valuedAt,
            onSelect = {
                draft = draft.copy(valuedAt = it)
                errors = errors - CreateAssetDraft.Field.VALUED_AT
                pickingDate = false
            },
            onDismiss = { pickingDate = false },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EditAssetSheet(
    asset: Asset,
    sessionStore: SessionStore,
    syncService: SyncService,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var draft by remember(asset) { mutableStateOf(UpdateAssetDraft.fromAsset(asset)) }
    var errors by remember { mutableStateOf<Map<UpdateAssetDraft.Field, String>>(emptyMap()) }
    var serverError by remember { mutableStateOf<String?>(null) }
    var isSaving by remember { mutableStateOf(false) }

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
                icon = draft.category.icon(),
                title = "Edit ${asset.kind.singular}",
                subtitle = "Update details for ${asset.name}. Currency stays locked to ${asset.currency}.",
                onDismiss = onDismiss,
                dismissEnabled = !isSaving,
            )
            serverError?.let { ErrorBanner(message = it) }

            AssetCategoryGrid(
                kind = asset.kind,
                selected = draft.category,
                onSelect = { draft = draft.copy(category = it) },
            )

            Column {
                OutlinedTextField(
                    value = draft.name,
                    onValueChange = {
                        draft = draft.copy(name = it)
                        errors = errors - UpdateAssetDraft.Field.NAME
                    },
                    label = { Text("Name") },
                    singleLine = true,
                    isError = UpdateAssetDraft.Field.NAME in errors,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[UpdateAssetDraft.Field.NAME])
            }

            if (draft.category == AssetCategory.EQUITY) {
                Column {
                    OutlinedTextField(
                        value = draft.quantityText,
                        onValueChange = {
                            draft = draft.copy(quantityText = it)
                            errors = errors - UpdateAssetDraft.Field.QUANTITY
                        },
                        label = { Text("Shares / quantity (optional)") },
                        singleLine = true,
                        isError = UpdateAssetDraft.Field.QUANTITY in errors,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    FieldErrorText(errors[UpdateAssetDraft.Field.QUANTITY])
                }
            }

            Column {
                OutlinedTextField(
                    value = draft.notes,
                    onValueChange = {
                        draft = draft.copy(notes = it)
                        errors = errors - UpdateAssetDraft.Field.NOTES
                    },
                    label = { Text("Notes (optional)") },
                    minLines = 2,
                    isError = UpdateAssetDraft.Field.NOTES in errors,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[UpdateAssetDraft.Field.NOTES])
            }

            BrandButton(
                text = "Save changes",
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
                            sessionStore.run { it.updateAsset(asset.id, res.getOrThrow()) }
                            syncService.notifyHoldingsChanged()
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t update."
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
fun ValuationEditorSheet(
    asset: Asset,
    editing: Valuation?,
    sessionStore: SessionStore,
    syncService: SyncService,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var draft by remember(editing) {
        mutableStateOf(
            if (editing != null) {
                ValuationDraft(
                    valueText = ExpenseDraft.format(editing.value),
                    valuedAt = CalendarDay.parse(editing.valuedAt) ?: LocalDate.now(),
                    note = editing.note.orEmpty(),
                )
            } else {
                ValuationDraft()
            }
        )
    }
    var errors by remember { mutableStateOf<Map<ValuationDraft.Field, String>>(emptyMap()) }
    var serverError by remember { mutableStateOf<String?>(null) }
    var isSaving by remember { mutableStateOf(false) }
    var pickingDate by remember { mutableStateOf(false) }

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
                icon = Icons.AutoMirrored.Rounded.TrendingUp,
                title = if (editing == null) "Update ${asset.kind.valueNoun}" else "Edit valuation",
                subtitle = "${asset.name} · ${asset.currency}",
                onDismiss = onDismiss,
                dismissEnabled = !isSaving,
            )
            serverError?.let { ErrorBanner(message = it) }

            Column {
                OutlinedTextField(
                    value = draft.valueText,
                    onValueChange = {
                        draft = draft.copy(valueText = it)
                        errors = errors - ValuationDraft.Field.VALUE
                    },
                    label = {
                        Text(
                            if (asset.category == AssetCategory.EQUITY && asset.quantity != null) {
                                "Price per share (${asset.currency})"
                            } else {
                                "${asset.kind.capitalizedValueNoun} (${asset.currency})"
                            },
                        )
                    },
                    singleLine = true,
                    isError = ValuationDraft.Field.VALUE in errors,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[ValuationDraft.Field.VALUE])
            }

            DateRowButton(
                label = "Date",
                date = draft.valuedAt,
                error = errors[ValuationDraft.Field.VALUED_AT],
                onClick = { pickingDate = true },
            )

            Column {
                OutlinedTextField(
                    value = draft.note,
                    onValueChange = {
                        draft = draft.copy(note = it)
                        errors = errors - ValuationDraft.Field.NOTE
                    },
                    label = { Text("Note (optional)") },
                    placeholder = { Text(asset.kind.valuationNotePlaceholder) },
                    singleLine = true,
                    isError = ValuationDraft.Field.NOTE in errors,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(errors[ValuationDraft.Field.NOTE])
            }

            BrandButton(
                text = if (editing == null) "Save valuation" else "Save changes",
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
                            val input = res.getOrThrow()
                            if (editing == null) {
                                sessionStore.run { it.addValuation(asset.id, input) }
                            } else {
                                sessionStore.run { it.updateValuation(asset.id, editing.id, input) }
                            }
                            syncService.notifyHoldingsChanged()
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save valuation."
                        } finally {
                            isSaving = false
                        }
                    }
                },
            )
        }
    }

    if (pickingDate) {
        SimpleDatePickerDialog(
            initial = draft.valuedAt,
            onSelect = {
                draft = draft.copy(valuedAt = it)
                errors = errors - ValuationDraft.Field.VALUED_AT
                pickingDate = false
            },
            onDismiss = { pickingDate = false },
        )
    }
}

@Composable
private fun AssetCategoryGrid(
    kind: AssetKind,
    selected: AssetCategory,
    onSelect: (AssetCategory) -> Unit,
) {
    val cats = AssetCategory.cases(kind)
    val cols = if (kind == AssetKind.ASSET) 4 else 3
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Category", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
        cats.chunked(cols).forEach { row ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { cat ->
                    val isSelected = selected == cat
                    Surface(
                        modifier = Modifier
                            .weight(1f)
                            .height(64.dp)
                            .clickable { onSelect(cat) },
                        shape = RoundedCornerShape(12.dp),
                        color = if (isSelected) BrandEmerald.copy(alpha = 0.13f) else MaterialTheme.colorScheme.surfaceVariant,
                        border = if (isSelected) BorderStroke(1.5.dp, BrandEmerald) else null,
                    ) {
                        Column(
                            modifier = Modifier.padding(4.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center,
                        ) {
                            Icon(
                                imageVector = cat.icon(),
                                contentDescription = null,
                                tint = if (isSelected) BrandEmerald else MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(20.dp),
                            )
                            Spacer(Modifier.height(3.dp))
                            Text(
                                text = cat.label,
                                style = MaterialTheme.typography.labelSmall,
                                color = if (isSelected) BrandEmerald else MaterialTheme.colorScheme.onSurface,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                textAlign = TextAlign.Center,
                            )
                        }
                    }
                }
                repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun DateRowButton(
    label: String,
    date: LocalDate,
    error: String?,
    onClick: () -> Unit,
) {
    Column {
        Surface(
            shape = RoundedCornerShape(12.dp),
            color = MaterialTheme.colorScheme.surfaceVariant,
            modifier = Modifier
                .fillMaxWidth()
                .clickable(onClick = onClick),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.CalendarToday, contentDescription = null, modifier = Modifier.size(18.dp))
                    Text(label, style = MaterialTheme.typography.bodyMedium)
                }
                Text(CalendarDay.string(date).mediumDate(), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
            }
        }
        FieldErrorText(error)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SimpleDatePickerDialog(
    initial: LocalDate,
    onSelect: (LocalDate) -> Unit,
    onDismiss: () -> Unit,
) {
    val state = rememberDatePickerState(
        initialSelectedDateMillis = initial.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
    )
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(
                onClick = {
                    val picked = state.selectedDateMillis?.let {
                        Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()
                    } ?: initial
                    onSelect(picked)
                },
            ) { Text("OK") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    ) {
        DatePicker(state = state)
    }
}
