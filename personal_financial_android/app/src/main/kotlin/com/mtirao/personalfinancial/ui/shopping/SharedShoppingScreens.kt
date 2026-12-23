package com.mtirao.personalfinancial.ui.shopping

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.LinkOff
import androidx.compose.material.icons.rounded.RadioButtonUnchecked
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Sell
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.SharedShoppingItem
import com.mtirao.personalfinancial.core.model.SharedShoppingList
import com.mtirao.personalfinancial.core.model.ShoppingListShareInfo
import com.mtirao.personalfinancial.core.model.ShoppingListStatus
import com.mtirao.personalfinancial.core.model.ShoppingPricing
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.core.network.BffApi
import com.mtirao.personalfinancial.core.network.WanakaApiClient
import com.mtirao.personalfinancial.data.AppPreferences
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.components.SheetHeader
import com.mtirao.personalfinancial.ui.components.SheetSectionCard
import com.mtirao.personalfinancial.ui.components.SheetSwitchCard
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.BrandSky
import com.mtirao.personalfinancial.ui.theme.mediumDate
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.math.BigDecimal

// MARK: - Owner Share ModalBottomSheet

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShoppingListShareSheet(
    listId: String,
    listTitle: String,
    controller: ShoppingController,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var shareInfo by remember { mutableStateOf<ShoppingListShareInfo?>(null) }
    var isLoading by remember { mutableStateOf(true) }
    var isRevoking by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var copied by remember { mutableStateOf(false) }
    var confirmingRevoke by remember { mutableStateOf(false) }

    LaunchedEffect(listId) {
        isLoading = true
        error = null
        try {
            shareInfo = controller.shareList(listId)
        } catch (e: ApiError) {
            error = e.errorDescription
        } catch (t: Throwable) {
            error = t.localizedMessage ?: "Couldn't create share link."
        } finally {
            isLoading = false
        }
    }

    ModalBottomSheet(
        onDismissRequest = { if (!isRevoking) onDismiss() },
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
                icon = Icons.Rounded.Share,
                title = "Share shopping list",
                subtitle = "Send this link to anyone — even without a Wanaka account.",
                onDismiss = onDismiss,
                dismissEnabled = !isRevoking,
                accentColor = BrandSky,
            )

            error?.let { ErrorBanner(message = it) }

            if (isLoading) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 28.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator()
                }
            } else if (shareInfo != null) {
                val url = shareInfo!!.shareUrl
                SheetSectionCard {
                    Text(
                        "Shareable link",
                        style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Text(
                        text = url,
                        style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace),
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        OutlinedButton(
                            onClick = {
                                val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                cm.setPrimaryClip(ClipData.newPlainText("Shopping list link", url))
                                copied = true
                                scope.launch {
                                    delay(1800)
                                    copied = false
                                }
                            },
                            modifier = Modifier.weight(1f),
                        ) {
                            Icon(Icons.Rounded.ContentCopy, contentDescription = null, modifier = Modifier.size(16.dp))
                            Text(if (copied) " Copied!" else " Copy link")
                        }
                    }
                }

                BrandButton(
                    text = "Share link…",
                    leadingIcon = Icons.Rounded.Share,
                    onClick = {
                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_SUBJECT, listTitle)
                            putExtra(Intent.EXTRA_TEXT, "Shopping list ($listTitle): $url")
                        }
                        context.startActivity(Intent.createChooser(sendIntent, "Share shopping list"))
                    },
                )

                SheetSectionCard {
                    Text("What recipients can do", style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold)
                    Text(
                        "• Mark items as bought or unbought and update prices\n" +
                            "• Changes sync live while the list is open\n" +
                            "• Opens directly in the Wanaka app if installed\n" +
                            "• Cannot add, delete, or edit list details",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }

                OutlinedButton(
                    onClick = { confirmingRevoke = true },
                    enabled = !isRevoking,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Icon(Icons.Rounded.LinkOff, contentDescription = null, tint = MaterialTheme.colorScheme.error, modifier = Modifier.size(18.dp))
                    Text(
                        if (isRevoking) " Revoking…" else " Stop sharing this list",
                        color = MaterialTheme.colorScheme.error,
                    )
                }
            }
        }
    }

    if (confirmingRevoke) {
        AlertDialog(
            onDismissRequest = { confirmingRevoke = false },
            title = { Text("Stop sharing this list?") },
            text = { Text("Anyone with the previous link will immediately lose access.") },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmingRevoke = false
                        isRevoking = true
                        error = null
                        scope.launch {
                            try {
                                controller.revokeShare(listId)
                                onDismiss()
                            } catch (e: ApiError) {
                                error = e.errorDescription
                            } catch (t: Throwable) {
                                error = t.localizedMessage ?: "Couldn't revoke share link."
                            } finally {
                                isRevoking = false
                            }
                        }
                    },
                ) { Text("Stop sharing", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = {
                TextButton(onClick = { confirmingRevoke = false }) { Text("Cancel") }
            },
        )
    }
}

// MARK: - Recipient Shared List Screen (works signed in OR signed out)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SharedShoppingListScreen(
    token: String,
    preferences: AppPreferences,
    onClose: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var api by remember { mutableStateOf<BffApi?>(null) }
    var list by remember { mutableStateOf<SharedShoppingList?>(null) }
    var isLoading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var editingPriceItem by remember { mutableStateOf<SharedShoppingItem?>(null) }

    suspend fun ensureApi(): BffApi {
        api?.let { return it }
        val url = preferences.getServerUrl()
        val created = BffApi(WanakaApiClient(baseUrl = url))
        api = created
        return created
    }

    suspend fun reload() {
        isLoading = true
        error = null
        try {
            list = ensureApi().sharedShoppingList(token)
        } catch (e: ApiError) {
            error = e.errorDescription
        } catch (t: Throwable) {
            error = t.localizedMessage ?: "Couldn't load shared shopping list."
        } finally {
            isLoading = false
        }
    }

    LaunchedEffect(token) { reload() }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(list?.displayTitle ?: "Shared shopping list", maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = {
                    IconButton(onClick = onClose) {
                        Icon(Icons.Rounded.Close, contentDescription = "Close")
                    }
                },
                actions = {
                    IconButton(
                        onClick = { scope.launch { reload() } },
                        enabled = !isLoading,
                    ) {
                        Icon(Icons.Rounded.Refresh, contentDescription = "Refresh")
                    }
                },
            )
        },
    ) { innerPadding ->
        val current = list
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            error?.let { msg -> item { ErrorBanner(message = msg) } }

            if (isLoading && current == null) {
                item {
                    Box(modifier = Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator()
                    }
                }
            } else if (current != null) {
                val editable = current.status == ShoppingListStatus.OPEN
                val progress = if (current.itemCount > 0) {
                    current.purchasedCount.toFloat() / current.itemCount.toFloat()
                } else {
                    0f
                }

                item {
                    SectionCard {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(current.store.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                                    current.store.address?.takeIf { it.isNotBlank() }?.let { addr ->
                                        Text(addr, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                    Text(
                                        "${current.shoppingDate.mediumDate()} · ${current.purchasedCount}/${current.itemCount} bought",
                                        style = MaterialTheme.typography.bodySmall.tabular(),
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                Text(
                                    current.totalAmount.money(current.currency),
                                    style = MaterialTheme.typography.titleLarge.tabular(),
                                    fontWeight = FontWeight.Bold,
                                )
                            }

                            LinearProgressIndicator(
                                progress = { progress },
                                modifier = Modifier.fillMaxWidth(),
                                color = BrandEmerald,
                            )

                            Text(
                                text = if (editable) {
                                    "Shared access: tap any item to mark it bought or update its price."
                                } else {
                                    "This shopping list has been completed and is read-only."
                                },
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }

                val unchecked = current.items.filter { !it.purchased }
                val purchased = current.items.filter { it.purchased }

                if (unchecked.isNotEmpty()) {
                    item {
                        Text(
                            "To buy (${unchecked.size})",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    items(unchecked, key = { it.id }) { item ->
                        SharedItemRow(
                            item = item,
                            currency = current.currency,
                            editable = editable,
                            onTogglePurchased = {
                                scope.launch {
                                    try {
                                        ensureApi().updateSharedShoppingItem(
                                            token = token,
                                            itemId = item.id,
                                            purchased = !item.purchased,
                                        )
                                        reload()
                                    } catch (e: ApiError) {
                                        error = e.errorDescription
                                    }
                                }
                            },
                            onEditPrice = { editingPriceItem = item },
                        )
                    }
                }

                if (purchased.isNotEmpty()) {
                    item {
                        Text(
                            "Bought (${purchased.size})",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    items(purchased, key = { it.id }) { item ->
                        SharedItemRow(
                            item = item,
                            currency = current.currency,
                            editable = editable,
                            onTogglePurchased = {
                                scope.launch {
                                    try {
                                        ensureApi().updateSharedShoppingItem(
                                            token = token,
                                            itemId = item.id,
                                            purchased = !item.purchased,
                                        )
                                        reload()
                                    } catch (e: ApiError) {
                                        error = e.errorDescription
                                    }
                                }
                            },
                            onEditPrice = { editingPriceItem = item },
                        )
                    }
                }
            }
        }
    }

    val priceItem = editingPriceItem
    val currentList = list
    if (priceItem != null && currentList != null) {
        SharedItemPriceSheet(
            item = priceItem,
            currency = currentList.currency,
            onSave = { purchased, unitPrice, totalPrice ->
                ensureApi().updateSharedShoppingItem(
                    token = token,
                    itemId = priceItem.id,
                    purchased = purchased,
                    unitPrice = unitPrice,
                    includeUnitPrice = true,
                    totalPrice = totalPrice,
                    includeTotalPrice = true,
                )
                reload()
            },
            onDismiss = { editingPriceItem = null },
        )
    }
}

@Composable
private fun SharedItemRow(
    item: SharedShoppingItem,
    currency: String,
    editable: Boolean,
    onTogglePurchased: () -> Unit,
    onEditPrice: () -> Unit,
) {
    SectionCard(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            IconButton(
                onClick = onTogglePurchased,
                enabled = editable,
            ) {
                Icon(
                    imageVector = if (item.purchased) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked,
                    contentDescription = if (item.purchased) "Mark unbought" else "Mark bought",
                    tint = if (item.purchased) BrandEmerald else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = item.product.name,
                    style = MaterialTheme.typography.bodyLarge,
                    fontWeight = FontWeight.Medium,
                    textDecoration = if (item.purchased) TextDecoration.LineThrough else null,
                    color = if (item.purchased) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface,
                )
                val qty = ShoppingPricing.formatQuantity(item.quantity, item.unit)
                val sub = item.product.subtitle?.let { "$it · $qty" } ?: qty
                Text(sub, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }

            Column(horizontalAlignment = Alignment.End) {
                Text(
                    text = item.effectiveTotal?.money(currency) ?: "—",
                    style = MaterialTheme.typography.bodyMedium.tabular(),
                    fontWeight = FontWeight.SemiBold,
                )
                item.unitPrice?.let { up ->
                    Text(
                        "${up.money(currency)}/${item.unit.shortLabel}",
                        style = MaterialTheme.typography.labelSmall.tabular(),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            if (editable) {
                Surface(
                    shape = CircleShape,
                    color = BrandEmerald.copy(alpha = 0.13f),
                    modifier = Modifier.clickable(onClick = onEditPrice),
                ) {
                    Text(
                        text = "Price",
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = BrandEmerald,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SharedItemPriceSheet(
    item: SharedShoppingItem,
    currency: String,
    onSave: suspend (purchased: Boolean, unitPrice: BigDecimal?, totalPrice: BigDecimal?) -> Unit,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var unitPriceText by remember(item) { mutableStateOf(item.unitPrice?.stripTrailingZeros()?.toPlainString().orEmpty()) }
    var totalPriceText by remember(item) { mutableStateOf(item.totalPrice?.stripTrailingZeros()?.toPlainString().orEmpty()) }
    var purchased by remember(item) { mutableStateOf(item.purchased) }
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
                icon = Icons.Rounded.Sell,
                title = "Update price",
                subtitle = "${item.product.name} · ${ShoppingPricing.formatQuantity(item.quantity, item.unit)}",
                onDismiss = onDismiss,
                dismissEnabled = !isSaving,
            )

            error?.let { ErrorBanner(message = it) }

            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = unitPriceText,
                    onValueChange = { raw ->
                        unitPriceText = raw
                        val up = ShoppingPricing.parseDecimal(raw)
                        if (up != null && up >= BigDecimal.ZERO) {
                            totalPriceText = ShoppingPricing.totalPrice(item.quantity, up).toPlainString()
                        }
                    },
                    label = { Text("Unit price ($currency)") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.weight(1f),
                )
                OutlinedTextField(
                    value = totalPriceText,
                    onValueChange = { raw ->
                        totalPriceText = raw
                        val tp = ShoppingPricing.parseDecimal(raw)
                        if (tp != null && tp >= BigDecimal.ZERO) {
                            ShoppingPricing.unitPrice(item.quantity, tp)?.let {
                                unitPriceText = it.stripTrailingZeros().toPlainString()
                            }
                        }
                    },
                    label = { Text("Total price ($currency)") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.weight(1f),
                )
            }

            SheetSwitchCard(
                title = "Mark as bought",
                subtitle = "Check this item off the shared list.",
                checked = purchased,
                onCheckedChange = { purchased = it },
            )

            BrandButton(
                text = "Save price",
                isLoading = isSaving,
                onClick = {
                    val up = if (unitPriceText.isBlank()) null else ShoppingPricing.parseDecimal(unitPriceText)
                    val tp = if (totalPriceText.isBlank()) null else ShoppingPricing.parseDecimal(totalPriceText)
                    if ((unitPriceText.isNotBlank() && (up == null || up < BigDecimal.ZERO)) ||
                        (totalPriceText.isNotBlank() && (tp == null || tp < BigDecimal.ZERO))
                    ) {
                        error = "Enter a valid non-negative price."
                        return@BrandButton
                    }
                    error = null
                    isSaving = true
                    scope.launch {
                        try {
                            onSave(purchased, up, tp)
                            onDismiss()
                        } catch (e: ApiError) {
                            error = e.errorDescription
                        } catch (t: Throwable) {
                            error = t.localizedMessage ?: "Couldn't update price."
                        } finally {
                            isSaving = false
                        }
                    }
                },
            )
        }
    }
}
