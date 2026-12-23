package com.mtirao.personalfinancial.ui.shopping

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.LocationOn
import androidx.compose.material.icons.rounded.Replay
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.ShoppingCart
import androidx.compose.material.icons.rounded.Storefront
import androidx.compose.material.icons.rounded.Tag
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.Product
import com.mtirao.personalfinancial.core.model.ProductPriceComparison
import com.mtirao.personalfinancial.core.model.ShoppingListDetail
import com.mtirao.personalfinancial.core.model.ShoppingListItem
import com.mtirao.personalfinancial.core.model.ShoppingListStatus
import com.mtirao.personalfinancial.core.model.ShoppingListSummary
import com.mtirao.personalfinancial.core.model.ShoppingPricing
import com.mtirao.personalfinancial.core.model.Store
import com.mtirao.personalfinancial.core.model.UpdateShoppingItemInput
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.data.SessionStore
import com.mtirao.personalfinancial.ui.components.AccountMenuButton
import com.mtirao.personalfinancial.ui.components.EmptyStateView
import com.mtirao.personalfinancial.ui.components.ErrorBanner
import com.mtirao.personalfinancial.ui.components.InvestorProfileBanner
import com.mtirao.personalfinancial.ui.components.SectionCard
import com.mtirao.personalfinancial.ui.navigation.AppSection
import com.mtirao.personalfinancial.ui.navigation.NavigationCoordinator
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.StatusOrange
import com.mtirao.personalfinancial.ui.theme.mediumDate
import com.mtirao.personalfinancial.ui.theme.money
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.launch

private enum class ShoppingTab(val label: String) {
    LISTS("Lists"),
    STORES("Stores"),
    PRICES("Prices"),
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShoppingScreen(
    controller: ShoppingController,
    sessionStore: SessionStore,
    coordinator: NavigationCoordinator,
    onBack: (() -> Unit)? = null,
    onOpenList: (String) -> Unit,
    onOpenProductPrices: (Product) -> Unit,
    onOpenProfile: () -> Unit,
) {
    val uiState by controller.state.collectAsState()
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()

    var tab by remember { mutableStateOf(ShoppingTab.LISTS) }
    var searchQuery by remember { mutableStateOf("") }
    var showingNewList by remember { mutableStateOf(false) }
    var editingStore by remember { mutableStateOf<Store?>(null) }
    var addingStore by remember { mutableStateOf(false) }
    var editingProduct by remember { mutableStateOf<Product?>(null) }
    var addingProduct by remember { mutableStateOf(false) }
    var deletingStore by remember { mutableStateOf<Store?>(null) }
    var deletingProduct by remember { mutableStateOf<Product?>(null) }
    var actionError by remember { mutableStateOf<String?>(null) }

    // Inline full-screen OSM picker overlay state
    var mapPickerRequest by remember { mutableStateOf<MapPickerRequest?>(null) }
    var pickedLocation by remember { mutableStateOf<PickedStoreLocation?>(null) }

    val baseCurrency = sessionState.preferences.baseCurrency

    LaunchedEffect(Unit) { controller.loadAll() }

    mapPickerRequest?.let { req ->
        StoreMapPickerScreen(
            initialName = req.name,
            initialAddress = req.address,
            initialLatitude = req.latitude,
            initialLongitude = req.longitude,
            onSelect = { loc ->
                pickedLocation = loc
                mapPickerRequest = null
            },
            onBack = { mapPickerRequest = null },
        )
        return
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Shopping") },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                        }
                    }
                },
                actions = {
                    IconButton(
                        onClick = {
                            coordinator.requireInvestorProfile(sessionState) {
                                when (tab) {
                                    ShoppingTab.LISTS -> showingNewList = true
                                    ShoppingTab.STORES -> addingStore = true
                                    ShoppingTab.PRICES -> addingProduct = true
                                }
                            }
                        },
                    ) {
                        Icon(Icons.Rounded.Add, contentDescription = "Add")
                    }
                    AccountMenuButton(
                        displayName = sessionState.displayName,
                        baseCurrency = baseCurrency,
                        onOpenProfile = onOpenProfile,
                        onSelectBaseCurrency = { code -> scope.launch { runCatching { sessionStore.setBaseCurrency(code) } } },
                        onSignOut = { scope.launch { sessionStore.logout() } },
                    )
                },
            )
        },
    ) { innerPadding ->
        PullToRefreshBox(
            isRefreshing = uiState.isLoading && (uiState.lists.isNotEmpty() || uiState.stores.isNotEmpty() || uiState.products.isNotEmpty()),
            onRefresh = { scope.launch { controller.loadAll() } },
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
        ) {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                item {
                    SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                        ShoppingTab.entries.forEachIndexed { idx, item ->
                            SegmentedButton(
                                selected = tab == item,
                                onClick = { tab = item },
                                shape = SegmentedButtonDefaults.itemShape(idx, ShoppingTab.entries.size),
                            ) {
                                Text(item.label)
                            }
                        }
                    }
                }

                item {
                    InvestorProfileBanner(
                        standing = sessionState.investorProfileStanding,
                        profile = sessionState.investorProfile,
                        onOpenAssessment = { coordinator.navigate(AppSection.INVESTING, openAssessment = true) },
                    )
                }

                actionError?.let { msg -> item { ErrorBanner(message = msg) } }
                uiState.loadError?.let { msg ->
                    item {
                        SectionCard {
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                ErrorBanner(message = msg)
                                TextButton(onClick = { scope.launch { controller.loadAll() } }) { Text("Try again") }
                            }
                        }
                    }
                }

                when (tab) {
                    ShoppingTab.LISTS -> {
                        val openLists = uiState.lists.filter { it.status == ShoppingListStatus.OPEN }
                        val completedLists = uiState.lists.filter { it.status == ShoppingListStatus.COMPLETED }
                        if (uiState.lists.isEmpty() && !uiState.isLoading) {
                            item {
                                EmptyStateView(
                                    icon = Icons.Rounded.ShoppingCart,
                                    title = "No shopping lists yet",
                                    description = "Create a list for your next store run. Completing it logs the expense and builds your price history.",
                                    primaryActionLabel = "New shopping list",
                                    onPrimaryAction = {
                                        coordinator.requireInvestorProfile(sessionState) { showingNewList = true }
                                    },
                                )
                            }
                        } else {
                            if (openLists.isNotEmpty()) {
                                item { Text("Active", style = MaterialTheme.typography.titleMedium) }
                                items(openLists, key = { it.id }) { list ->
                                    ShoppingListSummaryCard(
                                        list = list,
                                        onClick = { onOpenList(list.id) },
                                        onDuplicate = {
                                            coordinator.requireInvestorProfile(sessionState) {
                                                actionError = null
                                                scope.launch {
                                                    try {
                                                        val duplicated = controller.duplicateList(list.id)
                                                        onOpenList(duplicated.id)
                                                    } catch (e: ApiError) {
                                                        actionError = e.errorDescription
                                                    } catch (t: Throwable) {
                                                        actionError = t.localizedMessage ?: "Couldn’t duplicate shopping list."
                                                    }
                                                }
                                            }
                                        },
                                    )
                                }
                            }
                            if (completedLists.isNotEmpty()) {
                                item { Text("History", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 4.dp)) }
                                items(completedLists, key = { it.id }) { list ->
                                    ShoppingListSummaryCard(
                                        list = list,
                                        onClick = { onOpenList(list.id) },
                                        onDuplicate = {
                                            coordinator.requireInvestorProfile(sessionState) {
                                                actionError = null
                                                scope.launch {
                                                    try {
                                                        val duplicated = controller.duplicateList(list.id)
                                                        onOpenList(duplicated.id)
                                                    } catch (e: ApiError) {
                                                        actionError = e.errorDescription
                                                    } catch (t: Throwable) {
                                                        actionError = t.localizedMessage ?: "Couldn’t duplicate shopping list."
                                                    }
                                                }
                                            }
                                        },
                                    )
                                }
                            }
                        }
                    }

                    ShoppingTab.STORES -> {
                        if (uiState.stores.isEmpty() && !uiState.isLoading) {
                            item {
                                EmptyStateView(
                                    icon = Icons.Rounded.Storefront,
                                    title = "No stores saved yet",
                                    description = "Save the supermarkets and shops you visit with optional map pins to track where products are cheapest.",
                                    primaryActionLabel = "Add store",
                                    onPrimaryAction = {
                                        coordinator.requireInvestorProfile(sessionState) { addingStore = true }
                                    },
                                )
                            }
                        } else {
                            items(uiState.stores, key = { it.id }) { store ->
                                SectionCard(
                                    modifier = Modifier.clickable {
                                        coordinator.requireInvestorProfile(sessionState) { editingStore = store }
                                    },
                                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                                ) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                                    ) {
                                        Icon(
                                            imageVector = if (store.hasCoordinates) Icons.Rounded.LocationOn else Icons.Rounded.Storefront,
                                            contentDescription = null,
                                            tint = if (store.hasCoordinates) BrandEmerald else MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(store.name, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                                            if (!store.address.isNullOrBlank()) {
                                                Text(store.address!!, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                            }
                                        }
                                        IconButton(onClick = { deletingStore = store }) {
                                            Icon(Icons.Rounded.Delete, contentDescription = "Delete store", tint = MaterialTheme.colorScheme.error, modifier = Modifier.size(18.dp))
                                        }
                                    }
                                }
                            }
                        }
                    }

                    ShoppingTab.PRICES -> {
                        item {
                            OutlinedTextField(
                                value = searchQuery,
                                onValueChange = { searchQuery = it },
                                placeholder = { Text("Filter products…") },
                                leadingIcon = { Icon(Icons.Rounded.Search, contentDescription = null) },
                                singleLine = true,
                                shape = RoundedCornerShape(12.dp),
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                        val filtered = uiState.products.filter { p ->
                            searchQuery.isBlank() ||
                                p.name.contains(searchQuery, ignoreCase = true) ||
                                (p.brand?.contains(searchQuery, ignoreCase = true) == true)
                        }
                        if (filtered.isEmpty() && !uiState.isLoading) {
                            item {
                                EmptyStateView(
                                    icon = Icons.Rounded.Tag,
                                    title = if (uiState.products.isEmpty()) "No products yet" else "No matching products",
                                    description = "Add products to compare their normalized prices across stores over time.",
                                    primaryActionLabel = "Add product",
                                    onPrimaryAction = {
                                        coordinator.requireInvestorProfile(sessionState) { addingProduct = true }
                                    },
                                )
                            }
                        } else {
                            items(filtered, key = { it.id }) { product ->
                                SectionCard(
                                    modifier = Modifier.clickable { onOpenProductPrices(product) },
                                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                                ) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                    ) {
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(product.name, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                                            val meta = listOfNotNull(product.subtitle, product.defaultUnit.label).joinToString(" · ")
                                            Text(meta, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        }
                                        Row {
                                            IconButton(
                                                onClick = {
                                                    coordinator.requireInvestorProfile(sessionState) { editingProduct = product }
                                                },
                                            ) {
                                                Icon(Icons.Rounded.Edit, contentDescription = "Edit product", modifier = Modifier.size(18.dp))
                                            }
                                            IconButton(onClick = { deletingProduct = product }) {
                                                Icon(Icons.Rounded.Delete, contentDescription = "Delete product", tint = MaterialTheme.colorScheme.error, modifier = Modifier.size(18.dp))
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if (showingNewList) {
        ShoppingListEditorSheet(
            editing = null,
            stores = uiState.stores,
            defaultCurrency = baseCurrency,
            controller = controller,
            onCreated = { created -> onOpenList(created.id) },
            onUpdated = {},
            onDismiss = { showingNewList = false },
        )
    }

    if (addingStore || editingStore != null) {
        StoreEditorSheet(
            editing = editingStore,
            controller = controller,
            pickedLocation = pickedLocation,
            onOpenMapPicker = { name, address, lat, lon ->
                mapPickerRequest = MapPickerRequest(name, address, lat, lon)
            },
            onConsumePickedLocation = { pickedLocation = null },
            onDismiss = {
                addingStore = false
                editingStore = null
            },
        )
    }

    if (addingProduct || editingProduct != null) {
        ProductEditorSheet(
            editing = editingProduct,
            controller = controller,
            onDismiss = {
                addingProduct = false
                editingProduct = null
            },
        )
    }

    deletingStore?.let { s ->
        AlertDialog(
            onDismissRequest = { deletingStore = null },
            title = { Text("Delete ${s.name}?") },
            text = { Text("Stores referenced by existing shopping lists cannot be deleted.") },
            dismissButton = { TextButton(onClick = { deletingStore = null }) { Text("Cancel") } },
            confirmButton = {
                TextButton(
                    onClick = {
                        val id = s.id
                        deletingStore = null
                        actionError = null
                        scope.launch {
                            try {
                                controller.deleteStore(id)
                            } catch (e: ApiError) {
                                actionError = e.errorDescription
                            }
                        }
                    },
                ) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
        )
    }

    deletingProduct?.let { p ->
        AlertDialog(
            onDismissRequest = { deletingProduct = null },
            title = { Text("Delete ${p.name}?") },
            text = { Text("Products referenced by shopping lists cannot be deleted.") },
            dismissButton = { TextButton(onClick = { deletingProduct = null }) { Text("Cancel") } },
            confirmButton = {
                TextButton(
                    onClick = {
                        val id = p.id
                        deletingProduct = null
                        actionError = null
                        scope.launch {
                            try {
                                controller.deleteProduct(id)
                            } catch (e: ApiError) {
                                actionError = e.errorDescription
                            }
                        }
                    },
                ) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
        )
    }
}

private data class MapPickerRequest(
    val name: String,
    val address: String,
    val latitude: Double?,
    val longitude: Double?,
)

@Composable
private fun ShoppingListSummaryCard(
    list: ShoppingListSummary,
    onClick: () -> Unit,
    onDuplicate: () -> Unit,
) {
    val isCompleted = list.status == ShoppingListStatus.COMPLETED
    SectionCard(
        modifier = Modifier.clickable(onClick = onClick),
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(list.displayTitle, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                Text(
                    "${list.shoppingDate.mediumDate()} · ${list.purchasedCount}/${list.itemCount} items",
                    style = MaterialTheme.typography.bodySmall.tabular(),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    list.totalAmount.money(list.currency),
                    style = MaterialTheme.typography.bodyLarge.tabular(),
                    fontWeight = FontWeight.SemiBold,
                )
                Surface(
                    shape = CircleShape,
                    color = if (isCompleted) BrandEmerald.copy(alpha = 0.13f) else StatusOrange.copy(alpha = 0.13f),
                ) {
                    Text(
                        text = if (isCompleted) "Completed" else "Open",
                        style = MaterialTheme.typography.labelSmall,
                        color = if (isCompleted) BrandEmerald else StatusOrange,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
                    )
                }
            }
            IconButton(onClick = onDuplicate) {
                Icon(
                    Icons.Rounded.ContentCopy,
                    contentDescription = "Duplicate list",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShoppingListDetailScreen(
    listId: String,
    controller: ShoppingController,
    sessionStore: SessionStore,
    coordinator: NavigationCoordinator,
    onBack: () -> Unit,
    onOpenList: (String) -> Unit = {},
) {
    val uiState by controller.state.collectAsState()
    val sessionState by sessionStore.state.collectAsState()
    val scope = rememberCoroutineScope()

    var detail by remember(listId) { mutableStateOf<ShoppingListDetail?>(null) }
    var isLoading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var addingItem by remember { mutableStateOf(false) }
    var editingItem by remember { mutableStateOf<ShoppingListItem?>(null) }
    var editingHeader by remember { mutableStateOf(false) }
    var sharingList by remember { mutableStateOf(false) }
    var confirmingDelete by remember { mutableStateOf(false) }
    var alsoDeleteExpense by remember { mutableStateOf(false) }

    suspend fun reload() {
        isLoading = true
        error = null
        try {
            detail = controller.loadListDetail(listId)
        } catch (e: ApiError) {
            if (!e.isUnauthorized) error = e.errorDescription
        } catch (t: Throwable) {
            error = t.localizedMessage ?: "Couldn’t load shopping list."
        } finally {
            isLoading = false
        }
    }

    LaunchedEffect(listId) { reload() }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(detail?.displayTitle ?: "Shopping list", maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                    }
                },
                actions = {
                    val d = detail
                    if (d != null) {
                        if (d.status == ShoppingListStatus.OPEN) {
                            IconButton(
                                onClick = {
                                    coordinator.requireInvestorProfile(sessionState) { addingItem = true }
                                },
                            ) {
                                Icon(Icons.Rounded.Add, contentDescription = "Add item")
                            }
                            IconButton(
                                onClick = {
                                    coordinator.requireInvestorProfile(sessionState) { editingHeader = true }
                                },
                            ) {
                                Icon(Icons.Rounded.Edit, contentDescription = "Edit list")
                            }
                        }
                        IconButton(onClick = { sharingList = true }) {
                            Icon(Icons.Rounded.Share, contentDescription = "Share list")
                        }
                        IconButton(
                            onClick = {
                                coordinator.requireInvestorProfile(sessionState) {
                                    error = null
                                    scope.launch {
                                        try {
                                            val duplicated = controller.duplicateList(d.id)
                                            onOpenList(duplicated.id)
                                        } catch (e: ApiError) {
                                            error = e.errorDescription
                                        } catch (t: Throwable) {
                                            error = t.localizedMessage ?: "Couldn’t duplicate shopping list."
                                        }
                                    }
                                }
                            },
                        ) {
                            Icon(Icons.Rounded.ContentCopy, contentDescription = "Duplicate list")
                        }
                        IconButton(onClick = { confirmingDelete = true }) {
                            Icon(Icons.Rounded.Delete, contentDescription = "Delete list", tint = MaterialTheme.colorScheme.error)
                        }
                    }
                },
            )
        },
    ) { innerPadding ->
        val d = detail
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            error?.let { msg -> item { ErrorBanner(message = msg) } }

            if (isLoading && d == null) {
                item {
                    Box(modifier = Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator()
                    }
                }
            } else if (d != null) {
                item {
                    SectionCard {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                Column {
                                    Text(d.store.name, style = MaterialTheme.typography.titleMedium)
                                    Text(
                                        "${d.shoppingDate.mediumDate()} · ${d.category.label}",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                Text(d.totalAmount.money(d.currency), style = MaterialTheme.typography.titleLarge.tabular())
                            }
                            val pct = if (d.itemCount > 0) d.purchasedCount.toFloat() / d.itemCount else 0f
                            LinearProgressIndicator(
                                progress = { pct },
                                modifier = Modifier.fillMaxWidth().height(7.dp).clip(CircleShape),
                                color = BrandEmerald,
                                trackColor = MaterialTheme.colorScheme.surfaceVariant,
                            )
                            Text(
                                "${d.purchasedCount} of ${d.itemCount} items checked",
                                style = MaterialTheme.typography.bodySmall.tabular(),
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                            if (d.status == ShoppingListStatus.OPEN) {
                                Button(
                                    onClick = {
                                        coordinator.requireInvestorProfile(sessionState) {
                                            scope.launch {
                                                try {
                                                    detail = controller.completeList(d.id)
                                                } catch (e: ApiError) {
                                                    error = e.errorDescription
                                                }
                                            }
                                        }
                                    },
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Icon(Icons.Rounded.CheckCircle, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Text(" Complete list & log expense")
                                }
                            } else {
                                OutlinedButton(
                                    onClick = {
                                        coordinator.requireInvestorProfile(sessionState) {
                                            scope.launch {
                                                try {
                                                    detail = controller.reopenList(d.id)
                                                } catch (e: ApiError) {
                                                    error = e.errorDescription
                                                }
                                            }
                                        }
                                    },
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Icon(Icons.Rounded.Replay, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Text(" Reopen list for editing")
                                }
                            }
                        }
                    }
                }

                if (d.items.isEmpty()) {
                    item {
                        EmptyStateView(
                            icon = Icons.Rounded.ShoppingCart,
                            title = "Empty list",
                            description = "Add products with quantities and prices to build your basket.",
                            primaryActionLabel = if (d.status == ShoppingListStatus.OPEN) "Add item" else null,
                            onPrimaryAction = {
                                coordinator.requireInvestorProfile(sessionState) { addingItem = true }
                            },
                        )
                    }
                } else {
                    items(d.items, key = { it.id }) { item ->
                        val editable = d.status == ShoppingListStatus.OPEN
                        SectionCard(
                            modifier = Modifier.clickable(enabled = editable) {
                                coordinator.requireInvestorProfile(sessionState) { editingItem = item }
                            },
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Checkbox(
                                    checked = item.purchased,
                                    enabled = editable,
                                    onCheckedChange = { checked ->
                                        coordinator.requireInvestorProfile(sessionState) {
                                            scope.launch {
                                                try {
                                                    controller.updateItem(
                                                        d.id,
                                                        item.id,
                                                        UpdateShoppingItemInput(
                                                            unit = item.unit,
                                                            quantity = item.quantity,
                                                            unitPrice = item.unitPrice,
                                                            totalPrice = item.totalPrice,
                                                            purchased = checked,
                                                            notes = item.notes,
                                                        ),
                                                    )
                                                    reload()
                                                } catch (e: ApiError) {
                                                    error = e.errorDescription
                                                }
                                            }
                                        }
                                    },
                                )
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = item.product.name,
                                        style = MaterialTheme.typography.bodyLarge,
                                        textDecoration = if (item.purchased) TextDecoration.LineThrough else TextDecoration.None,
                                    )
                                    Text(
                                        text = buildString {
                                            append(ShoppingPricing.formatQuantity(item.quantity, item.unit))
                                            item.unitPrice?.let { append(" · ${it.money(d.currency)}/${item.unit.shortLabel}") }
                                        },
                                        style = MaterialTheme.typography.bodySmall.tabular(),
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                Column(horizontalAlignment = Alignment.End) {
                                    item.totalPrice?.let { tp ->
                                        Text(tp.money(d.currency), style = MaterialTheme.typography.bodyMedium.tabular(), fontWeight = FontWeight.SemiBold)
                                    }
                                    if (editable) {
                                        IconButton(
                                            onClick = {
                                                scope.launch {
                                                    try {
                                                        controller.deleteItem(d.id, item.id)
                                                        reload()
                                                    } catch (e: ApiError) {
                                                        error = e.errorDescription
                                                    }
                                                }
                                            },
                                        ) {
                                            Icon(Icons.Rounded.Delete, contentDescription = "Remove item", tint = MaterialTheme.colorScheme.error, modifier = Modifier.size(18.dp))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    val currentDetail = detail
    if (addingItem && currentDetail != null) {
        ShoppingItemEditorSheet(
            listId = currentDetail.id,
            editing = null,
            products = uiState.products,
            controller = controller,
            onSaved = { scope.launch { reload() } },
            onDismiss = { addingItem = false },
        )
    }

    editingItem?.let { item ->
        if (currentDetail != null) {
            ShoppingItemEditorSheet(
                listId = currentDetail.id,
                editing = item,
                products = uiState.products,
                controller = controller,
                onSaved = { scope.launch { reload() } },
                onDismiss = { editingItem = null },
            )
        }
    }

    if (sharingList && currentDetail != null) {
        ShoppingListShareSheet(
            listId = currentDetail.id,
            listTitle = currentDetail.displayTitle,
            controller = controller,
            onDismiss = { sharingList = false },
        )
    }

    if (editingHeader && currentDetail != null) {
        ShoppingListEditorSheet(
            editing = currentDetail,
            stores = uiState.stores,
            defaultCurrency = currentDetail.currency,
            controller = controller,
            onCreated = {},
            onUpdated = { detail = it },
            onDismiss = { editingHeader = false },
        )
    }

    if (confirmingDelete && currentDetail != null) {
        AlertDialog(
            onDismissRequest = { confirmingDelete = false },
            title = { Text("Delete shopping list?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Remove “${currentDetail.displayTitle}” and all its items?")
                    if (currentDetail.expenseId != null) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Checkbox(checked = alsoDeleteExpense, onCheckedChange = { alsoDeleteExpense = it })
                            Text("Also delete the linked expense", style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
            },
            dismissButton = { TextButton(onClick = { confirmingDelete = false }) { Text("Cancel") } },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmingDelete = false
                        scope.launch {
                            try {
                                controller.deleteList(currentDetail.id, deleteExpense = alsoDeleteExpense)
                                onBack()
                            } catch (e: ApiError) {
                                error = e.errorDescription
                            }
                        }
                    },
                ) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProductPriceCompareScreen(
    product: Product,
    controller: ShoppingController,
    baseCurrency: String,
    onBack: () -> Unit,
) {
    var comparison by remember(product.id) { mutableStateOf<ProductPriceComparison?>(null) }
    var isLoading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(product.id, baseCurrency) {
        isLoading = true
        error = null
        try {
            comparison = controller.productPrices(product.id, baseCurrency)
        } catch (e: ApiError) {
            if (!e.isUnauthorized) error = e.errorDescription
        } catch (t: Throwable) {
            error = t.localizedMessage ?: "Couldn’t load price comparison."
        } finally {
            isLoading = false
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(product.name) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
    ) { innerPadding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            error?.let { msg -> item { ErrorBanner(message = msg) } }
            val comp = comparison
            when {
                isLoading && comp == null -> {
                    item {
                        Box(modifier = Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator()
                        }
                    }
                }
                comp == null || comp.stores.isEmpty() -> {
                    item {
                        EmptyStateView(
                            icon = Icons.Rounded.Tag,
                            title = "No price history yet",
                            description = "Add ${product.name} with a price to a shopping list to start comparing stores.",
                        )
                    }
                }
                else -> {
                    if (comp.missingRates.isNotEmpty()) {
                        item {
                            Text(
                                "Some observations were excluded due to missing exchange rates: ${comp.missingRates.joinToString(", ")}.",
                                style = MaterialTheme.typography.bodySmall,
                                color = StatusOrange,
                            )
                        }
                    }
                    items(comp.stores, key = { it.id }) { summary ->
                        val isCheapest = comp.cheapestStoreId == summary.store.id
                        SectionCard {
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(summary.store.name, style = MaterialTheme.typography.titleMedium)
                                    if (isCheapest) {
                                        Surface(shape = CircleShape, color = BrandEmerald.copy(alpha = 0.14f)) {
                                            Text(
                                                "Cheapest",
                                                style = MaterialTheme.typography.labelSmall,
                                                color = BrandEmerald,
                                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                                            )
                                        }
                                    }
                                }
                                Text(
                                    "Latest: ${summary.latestNormalizedPrice.money(comp.currency)} / ${comp.normalizedUnit}",
                                    style = MaterialTheme.typography.titleLarge.tabular(),
                                    color = if (isCheapest) BrandEmerald else MaterialTheme.colorScheme.onSurface,
                                )
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                    Text(
                                        "Min ${summary.minNormalizedPrice.money(comp.currency)} · Avg ${summary.avgNormalizedPrice.money(comp.currency)}",
                                        style = MaterialTheme.typography.bodySmall.tabular(),
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                    Text(
                                        "${summary.observationCount} obs",
                                        style = MaterialTheme.typography.bodySmall.tabular(),
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                HorizontalDivider()
                                summary.observations.take(5).forEach { obs ->
                                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                        Text(obs.date.mediumDate(), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        Text(
                                            "${obs.unitPrice.money(obs.currency)}/${obs.unit.shortLabel}",
                                            style = MaterialTheme.typography.bodySmall.tabular(),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
