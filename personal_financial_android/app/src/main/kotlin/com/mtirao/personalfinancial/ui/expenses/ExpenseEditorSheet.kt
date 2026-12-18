package com.mtirao.personalfinancial.ui.expenses

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.material.icons.rounded.CalendarToday
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mtirao.personalfinancial.core.model.CalendarDay
import com.mtirao.personalfinancial.core.model.Expense
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.ExpenseDraft
import com.mtirao.personalfinancial.core.model.ExpenseInput
import com.mtirao.personalfinancial.core.model.FieldValidationErrors
import com.mtirao.personalfinancial.core.model.Month
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.core.outbox.PendingExpense
import com.mtirao.personalfinancial.data.AppPreferences
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.CurrencyPickerDialog
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.components.icon
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.mediumDate
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneOffset

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ExpenseEditorSheet(
    editing: Expense?,
    pendingItem: PendingExpense?,
    month: Month,
    baseCurrency: String,
    preferences: AppPreferences,
    onSave: suspend (ExpenseInput) -> Unit,
    onDelete: (suspend () -> Unit)?,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val amountFocus = remember { FocusRequester() }

    val defaultDate = remember(month) {
        val today = LocalDate.now()
        val currentMonth = Month.current(today)
        if (month < currentMonth) CalendarDay.parse(month.lastDay) ?: today else today
    }

    var draft by remember(editing) {
        mutableStateOf(
            if (editing != null) {
                ExpenseDraft.fromExpense(editing)
            } else {
                ExpenseDraft(currency = baseCurrency, category = ExpenseCategory.GROCERIES, date = defaultDate)
            }
        )
    }

    LaunchedEffect(editing) {
        if (editing == null) {
            val savedCat = preferences.getLastExpenseCategory()
            val savedCurr = preferences.getLastExpenseCurrency() ?: baseCurrency
            draft = draft.copy(category = savedCat, currency = savedCurr)
            runCatching { amountFocus.requestFocus() }
        }
    }

    var fieldErrors by remember { mutableStateOf<Map<ExpenseDraft.Field, String>>(emptyMap()) }
    var serverError by remember { mutableStateOf(pendingItem?.rejection) }
    var isSaving by remember { mutableStateOf(false) }
    var pickingCurrency by remember { mutableStateOf(false) }
    var pickingDate by remember { mutableStateOf(false) }
    var pickingTime by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }

    fun submit() {
        val result = draft.validate()
        result.onFailure { err ->
            fieldErrors = (err as? FieldValidationErrors)?.typedFields() ?: emptyMap()
            return
        }
        val input = result.getOrThrow()
        fieldErrors = emptyMap()
        serverError = null
        isSaving = true
        scope.launch {
            try {
                onSave(input)
                if (editing == null) {
                    preferences.setLastExpenseCategory(input.category)
                    preferences.setLastExpenseCurrency(input.currency)
                }
                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                onDismiss()
            } catch (e: ApiError) {
                serverError = e.errorDescription
            } catch (t: Throwable) {
                serverError = t.localizedMessage ?: "Couldn’t save expense."
            } finally {
                isSaving = false
            }
        }
    }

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
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = if (editing == null) "New expense" else "Edit expense",
                    style = MaterialTheme.typography.titleLarge,
                )
                if (onDelete != null) {
                    TextButton(onClick = { confirmDelete = true }, enabled = !isSaving) {
                        Icon(Icons.Rounded.Delete, contentDescription = null, tint = MaterialTheme.colorScheme.error, modifier = Modifier.size(18.dp))
                        Text(" Delete", color = MaterialTheme.colorScheme.error)
                    }
                }
            }

            serverError?.let { ErrorBanner(message = it) }

            // Amount + Currency pill
            Column {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    OutlinedTextField(
                        value = draft.amountText,
                        onValueChange = {
                            draft = draft.copy(amountText = it)
                            fieldErrors = fieldErrors - ExpenseDraft.Field.AMOUNT
                        },
                        placeholder = { Text("0.00", fontSize = 28.sp) },
                        textStyle = MaterialTheme.typography.headlineMedium.tabular(),
                        singleLine = true,
                        isError = ExpenseDraft.Field.AMOUNT in fieldErrors,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier
                            .weight(1f)
                            .focusRequester(amountFocus),
                    )
                    Surface(
                        shape = CircleShape,
                        color = MaterialTheme.colorScheme.surfaceVariant,
                        modifier = Modifier.clickable { pickingCurrency = true },
                    ) {
                        Text(
                            text = draft.currency,
                            style = MaterialTheme.typography.titleMedium,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
                        )
                    }
                }
                FieldErrorText(fieldErrors[ExpenseDraft.Field.AMOUNT])
            }

            // 4-column category grid (one tap per category)
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Category", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                val rows = ExpenseCategory.entries.chunked(4)
                rows.forEach { rowCats ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        rowCats.forEach { cat ->
                            val selected = draft.category == cat
                            Surface(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(64.dp)
                                    .clickable { draft = draft.copy(category = cat) },
                                shape = RoundedCornerShape(12.dp),
                                color = if (selected) BrandEmerald.copy(alpha = 0.13f) else MaterialTheme.colorScheme.surfaceVariant,
                                border = if (selected) BorderStroke(1.5.dp, BrandEmerald) else null,
                            ) {
                                Column(
                                    modifier = Modifier.padding(4.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.Center,
                                ) {
                                    Icon(
                                        imageVector = cat.icon(),
                                        contentDescription = null,
                                        tint = if (selected) BrandEmerald else MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.size(20.dp),
                                    )
                                    Spacer(Modifier.height(3.dp))
                                    Text(
                                        text = cat.label,
                                        style = MaterialTheme.typography.labelSmall,
                                        color = if (selected) BrandEmerald else MaterialTheme.colorScheme.onSurface,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        textAlign = TextAlign.Center,
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // Date & optional time
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.surfaceVariant,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { pickingDate = true },
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.CalendarToday, contentDescription = null, modifier = Modifier.size(18.dp))
                            Text("Date", style = MaterialTheme.typography.bodyMedium)
                        }
                        Text(
                            CalendarDay.string(draft.date).mediumDate(),
                            style = MaterialTheme.typography.bodyMedium,
                            fontWeight = FontWeight.SemiBold,
                        )
                    }
                }
                FieldErrorText(fieldErrors[ExpenseDraft.Field.DATE])

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.clickable(enabled = draft.includeTime) { pickingTime = true },
                    ) {
                        Icon(Icons.Rounded.Schedule, contentDescription = null, modifier = Modifier.size(18.dp))
                        Text(
                            text = if (draft.includeTime) "Time: ${ExpenseDraft.formatTime(draft.time)} (tap to change)" else "Record time of day",
                            style = MaterialTheme.typography.bodyMedium,
                        )
                    }
                    Switch(
                        checked = draft.includeTime,
                        onCheckedChange = { draft = draft.copy(includeTime = it) },
                    )
                }
            }

            // Optional description
            Column {
                OutlinedTextField(
                    value = draft.description,
                    onValueChange = {
                        draft = draft.copy(description = it)
                        fieldErrors = fieldErrors - ExpenseDraft.Field.DESCRIPTION
                    },
                    label = { Text("Description (optional)") },
                    placeholder = { Text("e.g. Coffee, weekly groceries") },
                    singleLine = true,
                    isError = ExpenseDraft.Field.DESCRIPTION in fieldErrors,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(fieldErrors[ExpenseDraft.Field.DESCRIPTION])
            }

            BrandButton(
                text = if (editing == null) "Add expense" else "Save changes",
                onClick = ::submit,
                isLoading = isSaving,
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
        val initialMillis = draft.date.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
        val state = rememberDatePickerState(initialSelectedDateMillis = initialMillis)
        DatePickerDialog(
            onDismissRequest = { pickingDate = false },
            confirmButton = {
                TextButton(
                    onClick = {
                        state.selectedDateMillis?.let { millis ->
                            val picked = Instant.ofEpochMilli(millis).atZone(ZoneOffset.UTC).toLocalDate()
                            draft = draft.copy(date = picked)
                            fieldErrors = fieldErrors - ExpenseDraft.Field.DATE
                        }
                        pickingDate = false
                    },
                ) { Text("OK") }
            },
            dismissButton = { TextButton(onClick = { pickingDate = false }) { Text("Cancel") } },
        ) {
            DatePicker(state = state)
        }
    }

    if (pickingTime) {
        val timeState = rememberTimePickerState(
            initialHour = draft.time.hour,
            initialMinute = draft.time.minute,
            is24Hour = true,
        )
        AlertDialog(
            onDismissRequest = { pickingTime = false },
            title = { Text("Time spent") },
            text = { TimePicker(state = timeState) },
            confirmButton = {
                TextButton(
                    onClick = {
                        draft = draft.copy(time = LocalTime.of(timeState.hour, timeState.minute))
                        pickingTime = false
                    },
                ) { Text("OK") }
            },
            dismissButton = { TextButton(onClick = { pickingTime = false }) { Text("Cancel") } },
        )
    }

    if (confirmDelete && onDelete != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete expense?") },
            text = { Text("This expense will be permanently removed.") },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmDelete = false
                        isSaving = true
                        scope.launch {
                            try {
                                onDelete()
                                onDismiss()
                            } catch (e: ApiError) {
                                serverError = e.errorDescription
                            } catch (t: Throwable) {
                                serverError = t.localizedMessage ?: "Couldn’t delete expense."
                            } finally {
                                isSaving = false
                            }
                        }
                    },
                ) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
        )
    }
}
