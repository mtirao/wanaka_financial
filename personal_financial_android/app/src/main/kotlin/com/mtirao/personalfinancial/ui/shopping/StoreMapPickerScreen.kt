package com.mtirao.personalfinancial.ui.shopping

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.LocationOn
import androidx.compose.material.icons.rounded.MyLocation
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import com.mtirao.personalfinancial.BuildConfig
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.StatusOrange
import com.mtirao.personalfinancial.ui.theme.tabular
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import okhttp3.Request
import org.osmdroid.events.MapEventsReceiver
import org.osmdroid.tileprovider.tilesource.TileSourceFactory
import org.osmdroid.util.GeoPoint
import org.osmdroid.views.MapView
import org.osmdroid.views.overlay.MapEventsOverlay
import org.osmdroid.views.overlay.Marker
import java.net.URLEncoder
import java.util.Locale

data class PickedStoreLocation(
    val name: String?,
    val address: String,
    val latitude: Double,
    val longitude: Double,
)

data class NominatimPlace(
    val id: String,
    val title: String,
    val address: String,
    val latitude: Double,
    val longitude: Double,
) {
    fun distanceMetersFrom(lat: Double, lon: Double): Float {
        val out = FloatArray(1)
        Location.distanceBetween(lat, lon, latitude, longitude, out)
        return out[0]
    }
}

private object NominatimClient {
    private val http = OkHttpClient()
    private val json = Json { ignoreUnknownKeys = true }
    private val userAgent = "PersonalFinancialAndroid/${BuildConfig.VERSION_NAME} (personal-finance-app)"

    @Serializable
    private data class SearchResultDto(
        @SerialName("place_id") val placeId: Long = 0L,
        val name: String? = null,
        @SerialName("display_name") val displayName: String = "",
        val lat: String = "0",
        val lon: String = "0",
    )

    @Serializable
    private data class ReverseResultDto(
        @SerialName("display_name") val displayName: String = "",
    )

    suspend fun search(query: String, nearLat: Double?, nearLon: Double?): List<NominatimPlace> =
        withContext(Dispatchers.IO) {
            val encoded = URLEncoder.encode(query.trim(), "UTF-8")
            val viewbox = if (nearLat != null && nearLon != null) {
                val delta = 0.15
                "&viewbox=${nearLon - delta},${nearLat + delta},${nearLon + delta},${nearLat - delta}"
            } else {
                ""
            }
            val url = "https://nominatim.openstreetmap.org/search?format=json&limit=15&addressdetails=1&q=$encoded$viewbox"
            val req = Request.Builder().url(url).header("User-Agent", userAgent).build()
            runCatching {
                http.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) return@use emptyList()
                    val body = resp.body?.string().orEmpty()
                    val parsed = json.decodeFromString<List<SearchResultDto>>(body)
                    val list = parsed.mapNotNull { dto ->
                        val lat = dto.lat.toDoubleOrNull() ?: return@mapNotNull null
                        val lon = dto.lon.toDoubleOrNull() ?: return@mapNotNull null
                        val title = dto.name?.takeIf { it.isNotBlank() }
                            ?: dto.displayName.substringBefore(",").ifBlank { query }
                        NominatimPlace(
                            id = "${dto.placeId}-$lat-$lon",
                            title = title,
                            address = dto.displayName,
                            latitude = lat,
                            longitude = lon,
                        )
                    }
                    if (nearLat != null && nearLon != null) {
                        list.sortedBy { it.distanceMetersFrom(nearLat, nearLon) }
                    } else {
                        list
                    }
                }
            }.getOrElse { emptyList() }
        }

    suspend fun reverseGeocode(lat: Double, lon: Double): String = withContext(Dispatchers.IO) {
        val url = String.format(
            Locale.US,
            "https://nominatim.openstreetmap.org/reverse?format=json&lat=%.6f&lon=%.6f",
            lat,
            lon,
        )
        val req = Request.Builder().url(url).header("User-Agent", userAgent).build()
        runCatching {
            http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use ""
                val body = resp.body?.string().orEmpty()
                json.decodeFromString<ReverseResultDto>(body).displayName
            }
        }.getOrElse { "" }
    }
}

@SuppressLint("MissingPermission")
private fun lastKnownDeviceLocation(context: Context): Pair<Double, Double>? {
    val fine = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
    val coarse = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
    if (!fine && !coarse) return null
    val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return null
    val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER)
    val best = providers.mapNotNull { runCatching { lm.getLastKnownLocation(it) }.getOrNull() }
        .maxByOrNull { it.time }
    return best?.let { it.latitude to it.longitude }
}

/**
 * Interactive OpenStreetMap (`osmdroid`) store picker with Nominatim search and reverse geocoding.
 * Zero API keys required; mirrors iOS `StoreMapPickerView.swift`.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StoreMapPickerScreen(
    initialName: String = "",
    initialAddress: String = "",
    initialLatitude: Double? = null,
    initialLongitude: Double? = null,
    onSelect: (PickedStoreLocation) -> Unit,
    onBack: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var deviceLocation by remember { mutableStateOf(lastKnownDeviceLocation(context)) }
    var searchQuery by remember {
        mutableStateOf(initialName.ifBlank { initialAddress })
    }
    var searchResults by remember { mutableStateOf<List<NominatimPlace>>(emptyList()) }
    var selectedPlaceId by remember { mutableStateOf<String?>(null) }
    var isSearching by remember { mutableStateOf(false) }
    var hasSearched by remember { mutableStateOf(false) }

    var pinPoint by remember {
        mutableStateOf(
            if (initialLatitude != null && initialLongitude != null) {
                GeoPoint(initialLatitude, initialLongitude)
            } else null
        )
    }
    var resolvedAddress by remember { mutableStateOf(initialAddress) }
    var resolvedName by remember { mutableStateOf<String?>(null) }
    var isGeocoding by remember { mutableStateOf(false) }

    val mapView = remember {
        MapView(context).apply {
            setTileSource(TileSourceFactory.MAPNIK)
            setMultiTouchControls(true)
            controller.setZoom(15.0)
            val start = pinPoint
                ?: deviceLocation?.let { GeoPoint(it.first, it.second) }
                ?: GeoPoint(40.4168, -3.7038)
            controller.setCenter(start)
        }
    }

    DisposableEffect(mapView) {
        mapView.onResume()
        onDispose { mapView.onPause() }
    }

    val locationPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions(),
    ) {
        val loc = lastKnownDeviceLocation(context)
        if (loc != null) {
            deviceLocation = loc
            if (pinPoint == null) {
                mapView.controller.animateTo(GeoPoint(loc.first, loc.second))
            }
        }
    }

    fun runSearch() {
        val q = searchQuery.trim()
        if (q.isEmpty()) return
        isSearching = true
        hasSearched = true
        scope.launch {
            val results = NominatimClient.search(q, deviceLocation?.first, deviceLocation?.second)
            searchResults = results
            selectedPlaceId = null
            isSearching = false
            results.firstOrNull()?.let { first ->
                mapView.controller.animateTo(GeoPoint(first.latitude, first.longitude))
                mapView.controller.setZoom(14.5)
            }
        }
    }

    fun dropPin(point: GeoPoint, placeName: String? = null, knownAddress: String? = null) {
        pinPoint = point
        resolvedName = placeName
        mapView.controller.animateTo(point)
        if (!knownAddress.isNullOrBlank()) {
            resolvedAddress = knownAddress
        } else {
            isGeocoding = true
            scope.launch {
                resolvedAddress = NominatimClient.reverseGeocode(point.latitude, point.longitude)
                isGeocoding = false
            }
        }
    }

    LaunchedEffect(Unit) {
        if (deviceLocation == null) {
            locationPermissionLauncher.launch(
                arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION),
            )
        }
        val initialPin = pinPoint
        if (initialPin != null && resolvedAddress.isBlank()) {
            isGeocoding = true
            resolvedAddress = NominatimClient.reverseGeocode(initialPin.latitude, initialPin.longitude)
            isGeocoding = false
        } else if (initialPin == null && searchQuery.isNotBlank()) {
            runSearch()
        }
    }

    // Keep osmdroid overlays synced with search results + selected pin.
    LaunchedEffect(searchResults, pinPoint, selectedPlaceId) {
        mapView.overlays.clear()
        mapView.overlays.add(
            MapEventsOverlay(
                object : MapEventsReceiver {
                    override fun singleTapConfirmedHelper(p: GeoPoint?): Boolean {
                        if (p != null) {
                            selectedPlaceId = null
                            dropPin(p)
                        }
                        return true
                    }

                    override fun longPressHelper(p: GeoPoint?): Boolean = false
                },
            )
        )
        searchResults.forEach { place ->
            val marker = Marker(mapView).apply {
                position = GeoPoint(place.latitude, place.longitude)
                title = place.title
                snippet = place.address
                setAnchor(Marker.ANCHOR_CENTER, Marker.ANCHOR_BOTTOM)
                setOnMarkerClickListener { _, _ ->
                    selectedPlaceId = place.id
                    dropPin(GeoPoint(place.latitude, place.longitude), placeName = place.title, knownAddress = place.address)
                    true
                }
            }
            mapView.overlays.add(marker)
        }
        val pin = pinPoint
        if (pin != null && selectedPlaceId == null) {
            val marker = Marker(mapView).apply {
                position = pin
                title = resolvedName ?: initialName.ifBlank { "Store" }
                setAnchor(Marker.ANCHOR_CENTER, Marker.ANCHOR_BOTTOM)
            }
            mapView.overlays.add(marker)
        }
        mapView.invalidate()
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Pick store on map") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Cancel")
                    }
                },
            )
        },
    ) { innerPadding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
        ) {
            // Search bar
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = searchQuery,
                    onValueChange = { searchQuery = it },
                    placeholder = { Text("Search store or address…") },
                    leadingIcon = { Icon(Icons.Rounded.Search, contentDescription = null) },
                    trailingIcon = {
                        if (isSearching) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                        } else if (searchQuery.isNotBlank()) {
                            TextButton(onClick = ::runSearch) { Text("Search") }
                        }
                    },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { runSearch() }),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            // Results list
            if (searchResults.isNotEmpty()) {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 180.dp),
                ) {
                    items(searchResults, key = { it.id }) { place ->
                        val isSelected = selectedPlaceId == place.id
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    selectedPlaceId = place.id
                                    dropPin(
                                        GeoPoint(place.latitude, place.longitude),
                                        placeName = place.title,
                                        knownAddress = place.address,
                                    )
                                }
                                .padding(horizontal = 16.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Icon(
                                imageVector = if (isSelected) Icons.Rounded.CheckCircle else Icons.Rounded.LocationOn,
                                contentDescription = null,
                                tint = if (isSelected) BrandEmerald else StatusOrange,
                                modifier = Modifier.size(20.dp),
                            )
                            Column(modifier = Modifier.weight(1f)) {
                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Text(place.title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    deviceLocation?.let { (lat, lon) ->
                                        val meters = place.distanceMetersFrom(lat, lon)
                                        val dist = if (meters >= 1000) String.format(Locale.US, "%.1f km", meters / 1000f) else "${meters.toInt()} m"
                                        Text("· $dist", style = MaterialTheme.typography.labelSmall.tabular(), color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                }
                                Text(place.address, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                        HorizontalDivider()
                    }
                }
            } else if (hasSearched && !isSearching) {
                Text(
                    "No places found. Try another search or tap anywhere on the map.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                )
            }

            // OpenStreetMap view
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
            ) {
                AndroidView(
                    factory = { mapView },
                    modifier = Modifier.fillMaxSize(),
                )
                FloatingActionButton(
                    onClick = {
                        val loc = lastKnownDeviceLocation(context)
                        if (loc != null) {
                            deviceLocation = loc
                            mapView.controller.animateTo(GeoPoint(loc.first, loc.second))
                            mapView.controller.setZoom(15.5)
                        } else {
                            locationPermissionLauncher.launch(
                                arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION),
                            )
                        }
                    },
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(14.dp),
                ) {
                    Icon(Icons.Rounded.MyLocation, contentDescription = "Center on my location")
                }
            }

            // Bottom selection bar
            Surface(tonalElevation = 3.dp, modifier = Modifier.fillMaxWidth()) {
                Column(
                    modifier = Modifier.padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    val pin = pinPoint
                    if (pin != null) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
                            Icon(Icons.Rounded.LocationOn, contentDescription = null, tint = BrandEmerald)
                            Column {
                                Text(
                                    text = when {
                                        isGeocoding -> "Detecting address…"
                                        resolvedAddress.isNotBlank() -> resolvedAddress
                                        else -> "Pinned location"
                                    },
                                    style = MaterialTheme.typography.bodyMedium,
                                    fontWeight = FontWeight.Medium,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    text = String.format(Locale.US, "%.5f, %.5f", pin.latitude, pin.longitude),
                                    style = MaterialTheme.typography.labelSmall.tabular(),
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    } else {
                        Text(
                            "Search for a store above, tap a marker, or tap anywhere on the map.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }

                    BrandButton(
                        text = "Use This Location",
                        enabled = pin != null && !isGeocoding,
                        onClick = {
                            val chosen = pinPoint ?: return@BrandButton
                            onSelect(
                                PickedStoreLocation(
                                    name = resolvedName,
                                    address = resolvedAddress,
                                    latitude = chosen.latitude,
                                    longitude = chosen.longitude,
                                )
                            )
                        },
                    )
                }
            }
        }
    }
}
