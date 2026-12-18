package com.mtirao.personalfinancial.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Logout
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.CurrencyExchange
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mtirao.personalfinancial.core.model.Profile
import com.mtirao.personalfinancial.core.model.SUPPORTED_CURRENCIES
import com.mtirao.personalfinancial.ui.theme.BrandGradient

@Composable
fun AccountMenuButton(
    displayName: String,
    baseCurrency: String,
    onOpenProfile: () -> Unit,
    onSelectBaseCurrency: (String) -> Unit,
    onSignOut: () -> Unit,
) {
    var menuExpanded by remember { mutableStateOf(false) }
    var pickingCurrency by remember { mutableStateOf(false) }
    val initials = remember(displayName) { Profile.initials(displayName).ifEmpty { "U" } }

    Box {
        Box(
            modifier = Modifier
                .padding(end = 8.dp)
                .size(34.dp)
                .clip(CircleShape)
                .background(BrandGradient)
                .clickable { menuExpanded = true }
                .semantics { contentDescription = "Account menu" },
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = initials,
                color = Color.White,
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
            )
        }

        DropdownMenu(
            expanded = menuExpanded,
            onDismissRequest = { menuExpanded = false },
        ) {
            Column(modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                Text(displayName, style = MaterialTheme.typography.titleMedium)
                Text(
                    "Base currency: $baseCurrency",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            HorizontalDivider()
            DropdownMenuItem(
                text = { Text("Profile") },
                leadingIcon = { Icon(Icons.Rounded.Person, contentDescription = null) },
                onClick = {
                    menuExpanded = false
                    onOpenProfile()
                },
            )
            DropdownMenuItem(
                text = { Text("Base currency ($baseCurrency)") },
                leadingIcon = { Icon(Icons.Rounded.CurrencyExchange, contentDescription = null) },
                onClick = {
                    menuExpanded = false
                    pickingCurrency = true
                },
            )
            HorizontalDivider()
            DropdownMenuItem(
                text = { Text("Sign out", color = MaterialTheme.colorScheme.error) },
                leadingIcon = {
                    Icon(
                        Icons.AutoMirrored.Rounded.Logout,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.error,
                    )
                },
                onClick = {
                    menuExpanded = false
                    onSignOut()
                },
            )
        }
    }

    if (pickingCurrency) {
        CurrencyPickerDialog(
            title = "Base currency",
            selected = baseCurrency,
            onSelect = { code ->
                pickingCurrency = false
                if (code != baseCurrency) onSelectBaseCurrency(code)
            },
            onDismiss = { pickingCurrency = false },
        )
    }
}

@Composable
fun CurrencyPickerDialog(
    title: String,
    selected: String,
    onSelect: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            LazyColumn {
                items(SUPPORTED_CURRENCIES) { code ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onSelect(code) }
                            .padding(vertical = 12.dp, horizontal = 8.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = code,
                            style = MaterialTheme.typography.bodyLarge,
                            fontWeight = if (code == selected) FontWeight.SemiBold else FontWeight.Normal,
                        )
                        if (code == selected) {
                            Icon(
                                imageVector = Icons.Rounded.Check,
                                contentDescription = "Selected",
                                tint = MaterialTheme.colorScheme.primary,
                            )
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Close") }
        },
    )
}
