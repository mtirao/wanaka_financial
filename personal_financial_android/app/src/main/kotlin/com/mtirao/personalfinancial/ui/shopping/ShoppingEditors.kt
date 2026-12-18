package com.mtirao.personalfinancial.ui.shopping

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
import androidx.compose.material.icons.rounded.CalendarToday
import androidx.compose.material.icons.rounded.Map
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuAnchorType
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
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
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.CalendarDay
import com.mtirao.personalfinancial.core.model.CreateShoppingItemInput
import com.mtirao.personalfinancial.core.model.CreateShoppingListInput
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.PricingUnit
import com.mtirao.personalfinancial.core.model.Product
import com.mtirao.personalfinancial.core.model.ProductInput
import com.mtirao.personalfinancial.core.model.ShoppingListDetail
import com.mtirao.personalfinancial.core.model.ShoppingListItem
import com.mtirao.personalfinancial.core.model.ShoppingPricing
import com.mtirao.personalfinancial.core.model.Store
import com.mtirao.personalfinancial.core.model.StoreInput
import com.mtirao.personalfinancial.core.model.UpdateShoppingItemInput
import com.mtirao.personalfinancial.core.model.UpdateShoppingListInput
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.CurrencyPickerDialog
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.theme.mediumDate
import kotlinx.coroutines.launch
import java.math.BigDecimal
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StoreEditorSheet(
    editing: Store?,
    controller: ShoppingController,
    pickedLocation: PickedStoreLocation?,
    onOpenMapPicker: (name: String, address: String, lat: Double?, lon: Double?) -> Unit,
    onConsumePickedLocation: () -> Unit,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var name by remember(editing) { mutableStateOf(editing?.name.orEmpty()) }
    var address by remember(editing) { mutableStateOf(editing?.address.orEmpty()) }
    var latitude by remember(editing) { mutableStateOf(editing?.latitude) }
    var longitude by remember(editing) { mutableStateOf(editing?.longitude) }
    var nameError by remember { mutableStateOf<String?>(null) }
    var serverError by remember { mutableStateOf<String?>(null) }
    var isSaving by remember { mutableStateOf(false) }

    if (pickedLocation != null) {
        if (name.isBlank() && !pickedLocation.name.isNullOrBlank()) name = pickedLocation.name
        if (pickedLocation.address.isNotBlank()) address = pickedLocation.address
        latitude = pickedLocation.latitude
        longitude = pickedLocation.longitude
        onConsumePickedLocation()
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
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text(if (editing == null) "New store" else "Edit store", style = MaterialTheme.typography.titleLarge)
            serverError?.let { ErrorBanner(message = it) }

            Column {
                OutlinedTextField(
                    value = name,
                    onValueChange = {
                        name = it
                        nameError = null
                    },
                    label = { Text("Store name") },
                    placeholder = { Text("e.g. Mercadona, Whole Foods") },
                    singleLine = true,
                    isError = nameError != null,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(nameError)
            }

            OutlinedTextField(
                value = address,
                onValueChange = { address = it },
                label = { Text("Address (optional)") },
                singleLine = false,
                maxLines = 2,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )

            OutlinedButton(
                onClick = { onOpenMapPicker(name, address, latitude, longitude) },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Icon(Icons.Rounded.Map, contentDescription = null, modifier = Modifier.size(18.dp))
                Text(
                    if (latitude != null && longitude != null) {
                        String.format(Locale.US, " Update map pin (%.4f, %.4f)", latitude, longitude)
                    } else {
                        " Pick location on OpenStreetMap"
                    },
                )
            }

            BrandButton(
                text = if (editing == null) "Save store" else "Save changes",
                isLoading = isSaving,
                onClick = {
                    val trimmed = name.trim()
                    if (trimmed.isEmpty()) {
                        nameError = "Enter a store name"
                        return@BrandButton
                    }
                    serverError = null
                    isSaving = true
                    scope.launch {
                        try {
                            val input = StoreInput(
                                name = trimmed,
                                address = address.trim().ifEmpty { null },
                                latitude = latitude,
                                longitude = longitude,
                            )
                            if (editing == null) controller.createStore(input) else controller.updateStore(editing.id, input)
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save store."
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
fun ProductEditorSheet(
    editing: Product?,
    controller: ShoppingController,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var name by remember(editing) { mutableStateOf(editing?.name.orEmpty()) }
    var brand by remember(editing) { mutableStateOf(editing?.brand.orEmpty()) }
    var presentation by remember(editing) { mutableStateOf(editing?.presentation.orEmpty()) }
    var unit by remember(editing) { mutableStateOf(editing?.defaultUnit ?: PricingUnit.UNIT) }
    var unitMenuOpen by remember { mutableStateOf(false) }
    var nameError by remember { mutableStateOf<String?>(null) }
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
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text(if (editing == null) "New product" else "Edit product", style = MaterialTheme.typography.titleLarge)
            serverError?.let { ErrorBanner(message = it) }

            Column {
                OutlinedTextField(
                    value = name,
                    onValueChange = {
                        name = it
                        nameError = null
                    },
                    label = { Text("Product name") },
                    placeholder = { Text("e.g. Whole Milk, Olive Oil") },
                    singleLine = true,
                    isError = nameError != null,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(nameError)
            }

            OutlinedTextField(
                value = brand,
                onValueChange = { brand = it },
                label = { Text("Brand (optional)") },
                singleLine = true,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )

            OutlinedTextField(
                value = presentation,
                onValueChange = { presentation = it },
                label = { Text("Size / pack (optional)") },
                placeholder = { Text("e.g. 1L bottle, 500g bag") },
                singleLine = true,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )

            ExposedDropdownMenuBox(expanded = unitMenuOpen, onExpandedChange = { unitMenuOpen = it }) {
                OutlinedTextField(
                    value = unit.label,
                    onValueChange = {},
                    readOnly = true,
                    label = { Text("Default pricing unit") },
                    trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = unitMenuOpen) },
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .menuAnchor(MenuAnchorType.PrimaryNotEditable),
                )
                ExposedDropdownMenu(expanded = unitMenuOpen, onDismissRequest = { unitMenuOpen = false }) {
                    PricingUnit.entries.forEach { u ->
                        DropdownMenuItem(
                            text = { Text(u.label) },
                            onClick = {
                                unit = u
                                unitMenuOpen = false
                            },
                        )
                    }
                }
            }

            BrandButton(
                text = if (editing == null) "Save product" else "Save changes",
                isLoading = isSaving,
                onClick = {
                    val trimmed = name.trim()
                    if (trimmed.isEmpty()) {
                        nameError = "Enter a product name"
                        return@BrandButton
                    }
                    serverError = null
                    isSaving = true
                    scope.launch {
                        try {
                            val input = ProductInput(
                                name = trimmed,
                                brand = brand.trim().ifEmpty { null },
                                presentation = presentation.trim().ifEmpty { null },
                                defaultUnit = unit,
                            )
                            if (editing == null) controller.createProduct(input) else controller.updateProduct(editing.id, input)
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save product."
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
fun ShoppingListEditorSheet(
    editing: ShoppingListDetail?,
    stores: List<Store>,
    defaultCurrency: String,
    controller: ShoppingController,
    onCreated: (ShoppingListDetail) -> Unit,
    onUpdated: (ShoppingListDetail) -> Unit,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var selectedStore by remember(editing, stores) {
        mutableStateOf(editing?.store ?: stores.firstOrNull())
    }
    var title by remember(editing) { mutableStateOf(editing?.title.orEmpty()) }
    var date by remember(editing) {
        mutableStateOf(editing?.shoppingDate?.let(CalendarDay::parse) ?: LocalDate.now())
    }
    var currency by remember(editing) { mutableStateOf(editing?.currency ?: defaultCurrency) }
    var category by remember(editing) { mutableStateOf(editing?.category ?: ExpenseCategory.GROCERIES) }
    var notes by remember(editing) { mutableStateOf(editing?.notes.orEmpty()) }

    var storeMenuOpen by remember { mutableStateOf(false) }
    var categoryMenuOpen by remember { mutableStateOf(false) }
    var pickingCurrency by remember { mutableStateOf(false) }
    var pickingDate by remember { mutableStateOf(false) }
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
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text(if (editing == null) "New shopping list" else "Edit shopping list", style = MaterialTheme.typography.titleLarge)
            serverError?.let { ErrorBanner(message = it) }

            if (stores.isEmpty()) {
                ErrorBanner(message = "Add a store in the Stores tab first before creating a shopping list.")
            } else {
                ExposedDropdownMenuBox(expanded = storeMenuOpen, onExpandedChange = { storeMenuOpen = it }) {
                    OutlinedTextField(
                        value = selectedStore?.name.orEmpty(),
                        onValueChange = {},
                        readOnly = true,
                        label = { Text("Store") },
                        trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = storeMenuOpen) },
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .menuAnchor(MenuAnchorType.PrimaryNotEditable),
                    )
                    ExposedDropdownMenu(expanded = storeMenuOpen, onDismissRequest = { storeMenuOpen = false }) {
                        stores.forEach { s ->
                            DropdownMenuItem(
                                text = { Text(s.name) },
                                onClick = {
                                    selectedStore = s
                                    storeMenuOpen = false
                                },
                            )
                        }
                    }
                }
            }

            OutlinedTextField(
                value = title,
                onValueChange = { title = it },
                label = { Text("Title (optional)") },
                placeholder = { Text("e.g. Weekly groceries, BBQ supplies") },
                singleLine = true,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.surfaceVariant,
                    modifier = Modifier
                        .weight(1f)
                        .clickable { pickingDate = true },
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 14.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.CalendarToday, contentDescription = null, modifier = Modifier.size(18.dp))
                            Text(CalendarDay.string(date).mediumDate(), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                        }
                    }
                }
                Surface(
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.surfaceVariant,
                    modifier = Modifier.clickable { pickingCurrency = true },
                ) {
                    Text(currency, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp))
                }
            }

            ExposedDropdownMenuBox(expanded = categoryMenuOpen, onExpandedChange = { categoryMenuOpen = it }) {
                OutlinedTextField(
                    value = category.label,
                    onValueChange = {},
                    readOnly = true,
                    label = { Text("Expense category when completed") },
                    trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = categoryMenuOpen) },
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .menuAnchor(MenuAnchorType.PrimaryNotEditable),
                )
                ExposedDropdownMenu(expanded = categoryMenuOpen, onDismissRequest = { categoryMenuOpen = false }) {
                    ExpenseCategory.entries.forEach { cat ->
                        DropdownMenuItem(
                            text = { Text(cat.label) },
                            onClick = {
                                category = cat
                                categoryMenuOpen = false
                            },
                        )
                    }
                }
            }

            OutlinedTextField(
                value = notes,
                onValueChange = { notes = it },
                label = { Text("Notes (optional)") },
                minLines = 2,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )

            BrandButton(
                text = if (editing == null) "Create list" else "Save changes",
                enabled = selectedStore != null,
                isLoading = isSaving,
                onClick = {
                    val store = selectedStore ?: return@BrandButton
                    serverError = null
                    isSaving = true
                    scope.launch {
                        try {
                            if (editing == null) {
                                val created = controller.createList(
                                    CreateShoppingListInput(
                                        storeId = store.id,
                                        title = title.trim().ifEmpty { null },
                                        shoppingDate = CalendarDay.string(date),
                                        currency = currency,
                                        category = category,
                                        notes = notes.trim().ifEmpty { null },
                                    )
                                )
                                onCreated(created)
                            } else {
                                val updated = controller.updateList(
                                    editing.id,
                                    UpdateShoppingListInput(
                                        storeId = store.id,
                                        title = title.trim().ifEmpty { null },
                                        shoppingDate = CalendarDay.string(date),
                                        currency = currency,
                                        category = category,
                                        notes = notes.trim().ifEmpty { null },
                                    ),
                                )
                                onUpdated(updated)
                            }
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save list."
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
            selected = currency,
            onSelect = {
                currency = it
                pickingCurrency = false
            },
            onDismiss = { pickingCurrency = false },
        )
    }

    if (pickingDate) {
        val state = rememberDatePickerState(
            initialSelectedDateMillis = date.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
        )
        DatePickerDialog(
            onDismissRequest = { pickingDate = false },
            confirmButton = {
                TextButton(
                    onClick = {
                        state.selectedDateMillis?.let {
                            date = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()
                        }
                        pickingDate = false
                    },
                ) { Text("OK") }
            },
            dismissButton = { TextButton(onClick = { pickingDate = false }) { Text("Cancel") } },
        ) { DatePicker(state = state) }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShoppingItemEditorSheet(
    listId: String,
    editing: ShoppingListItem?,
    products: List<Product>,
    controller: ShoppingController,
    onSaved: () -> Unit,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var selectedProduct by remember(editing, products) {
        mutableStateOf(editing?.product ?: products.firstOrNull())
    }
    var unit by remember(editing) { mutableStateOf(editing?.unit ?: selectedProduct?.defaultUnit ?: PricingUnit.UNIT) }
    var quantityText by remember(editing) {
        mutableStateOf(editing?.quantity?.stripTrailingZeros()?.toPlainString() ?: "1")
    }
    var unitPriceText by remember(editing) {
        mutableStateOf(editing?.unitPrice?.stripTrailingZeros()?.toPlainString().orEmpty())
    }
    var totalPriceText by remember(editing) {
        mutableStateOf(editing?.totalPrice?.stripTrailingZeros()?.toPlainString().orEmpty())
    }
    var purchased by remember(editing) { mutableStateOf(editing?.purchased ?: false) }
    var notes by remember(editing) { mutableStateOf(editing?.notes.orEmpty()) }

    var productMenuOpen by remember { mutableStateOf(false) }
    var unitMenuOpen by remember { mutableStateOf(false) }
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
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text(if (editing == null) "Add item" else "Edit item", style = MaterialTheme.typography.titleLarge)
            serverError?.let { ErrorBanner(message = it) }

            if (editing == null) {
                if (products.isEmpty()) {
                    ErrorBanner(message = "Add products in the Prices tab first before adding items.")
                } else {
                    ExposedDropdownMenuBox(expanded = productMenuOpen, onExpandedChange = { productMenuOpen = it }) {
                        OutlinedTextField(
                            value = selectedProduct?.let { p ->
                                p.subtitle?.let { "${p.name} ($it)" } ?: p.name
                            }.orEmpty(),
                            onValueChange = {},
                            readOnly = true,
                            label = { Text("Product") },
                            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = productMenuOpen) },
                            shape = RoundedCornerShape(12.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .menuAnchor(MenuAnchorType.PrimaryNotEditable),
                        )
                        ExposedDropdownMenu(expanded = productMenuOpen, onDismissRequest = { productMenuOpen = false }) {
                            products.forEach { p ->
                                DropdownMenuItem(
                                    text = { Text(p.subtitle?.let { "${p.name} · $it" } ?: p.name) },
                                    onClick = {
                                        selectedProduct = p
                                        unit = p.defaultUnit
                                        productMenuOpen = false
                                    },
                                )
                            }
                        }
                    }
                }
            } else {
                Text(editing.product.name, style = MaterialTheme.typography.titleMedium)
            }

            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = quantityText,
                    onValueChange = { raw ->
                        quantityText = raw
                        val q = ShoppingPricing.parseDecimal(raw)
                        val up = ShoppingPricing.parseDecimal(unitPriceText)
                        if (q != null && up != null && q > BigDecimal.ZERO) {
                            totalPriceText = ShoppingPricing.totalPrice(q, up).toPlainString()
                        }
                    },
                    label = { Text("Quantity") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.weight(1f),
                )
                ExposedDropdownMenuBox(
                    expanded = unitMenuOpen,
                    onExpandedChange = { unitMenuOpen = it },
                    modifier = Modifier.weight(1f),
                ) {
                    OutlinedTextField(
                        value = unit.shortLabel,
                        onValueChange = {},
                        readOnly = true,
                        label = { Text("Unit") },
                        trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = unitMenuOpen) },
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .menuAnchor(MenuAnchorType.PrimaryNotEditable),
                    )
                    ExposedDropdownMenu(expanded = unitMenuOpen, onDismissRequest = { unitMenuOpen = false }) {
                        PricingUnit.entries.forEach { u ->
                            DropdownMenuItem(
                                text = { Text(u.label) },
                                onClick = {
                                    unit = u
                                    unitMenuOpen = false
                                },
                            )
                        }
                    }
                }
            }

            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = unitPriceText,
                    onValueChange = { raw ->
                        unitPriceText = raw
                        val q = ShoppingPricing.parseDecimal(quantityText)
                        val up = ShoppingPricing.parseDecimal(raw)
                        if (q != null && up != null && q > BigDecimal.ZERO) {
                            totalPriceText = ShoppingPricing.totalPrice(q, up).toPlainString()
                        }
                    },
                    label = { Text("Unit price") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.weight(1f),
                )
                OutlinedTextField(
                    value = totalPriceText,
                    onValueChange = { raw ->
                        totalPriceText = raw
                        val q = ShoppingPricing.parseDecimal(quantityText)
                        val tp = ShoppingPricing.parseDecimal(raw)
                        if (q != null && tp != null && q > BigDecimal.ZERO) {
                            ShoppingPricing.unitPrice(q, tp)?.let {
                                unitPriceText = it.stripTrailingZeros().toPlainString()
                            }
                        }
                    },
                    label = { Text("Total price") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.weight(1f),
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("Purchased", style = MaterialTheme.typography.bodyMedium)
                Switch(checked = purchased, onCheckedChange = { purchased = it })
            }

            OutlinedTextField(
                value = notes,
                onValueChange = { notes = it },
                label = { Text("Notes (optional)") },
                singleLine = true,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )

            BrandButton(
                text = if (editing == null) "Add item" else "Save item",
                enabled = editing != null || selectedProduct != null,
                isLoading = isSaving,
                onClick = {
                    val qty = ShoppingPricing.parseDecimal(quantityText)
                    if (qty == null || qty <= BigDecimal.ZERO) {
                        serverError = "Enter a valid positive quantity."
                        return@BrandButton
                    }
                    val up = ShoppingPricing.parseDecimal(unitPriceText)
                    val tp = ShoppingPricing.parseDecimal(totalPriceText)
                    serverError = null
                    isSaving = true
                    scope.launch {
                        try {
                            if (editing == null) {
                                val product = selectedProduct ?: return@launch
                                controller.addItem(
                                    listId,
                                    CreateShoppingItemInput(
                                        productId = product.id,
                                        unit = unit,
                                        quantity = qty,
                                        unitPrice = up,
                                        totalPrice = tp,
                                        purchased = purchased,
                                        notes = notes.trim().ifEmpty { null },
                                    ),
                                )
                            } else {
                                controller.updateItem(
                                    listId,
                                    editing.id,
                                    UpdateShoppingItemInput(
                                        unit = unit,
                                        quantity = qty,
                                        unitPrice = up,
                                        totalPrice = tp,
                                        purchased = purchased,
                                        notes = notes.trim().ifEmpty { null },
                                    ),
                                )
                            }
                            onSaved()
                            onDismiss()
                        } catch (e: ApiError) {
                            serverError = e.errorDescription
                        } catch (t: Throwable) {
                            serverError = t.localizedMessage ?: "Couldn’t save item."
                        } finally {
                            isSaving = false
                        }
                    }
                },
            )
        }
    }
}
