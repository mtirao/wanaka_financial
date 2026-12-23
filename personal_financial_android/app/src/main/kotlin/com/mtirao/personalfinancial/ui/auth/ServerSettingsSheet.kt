package com.mtirao.personalfinancial.ui.auth

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Dns
import com.mtirao.personalfinancial.data.AppPreferences
import com.mtirao.personalfinancial.ui.components.BrandButton
import com.mtirao.personalfinancial.ui.components.FieldErrorText
import com.mtirao.personalfinancial.ui.components.SheetHeader

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ServerSettingsSheet(
    currentUrl: String,
    defaultUrl: String,
    onSave: (String?) -> Unit,
    onDismiss: () -> Unit,
) {
    var input by remember { mutableStateOf(currentUrl) }
    var error by remember { mutableStateOf<String?>(null) }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp)
                .padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            SheetHeader(
                icon = Icons.Rounded.Dns,
                title = "Server address",
                subtitle = "Configure the Personal Financial backend API URL.",
                onDismiss = onDismiss,
            )
            Text(
                "On an emulator, $defaultUrl reaches your host computer. On a physical phone on Wi-Fi, use http://<Your-Mac>.local:4000/api or its LAN IP.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            Column {
                OutlinedTextField(
                    value = input,
                    onValueChange = {
                        input = it
                        error = null
                    },
                    label = { Text("API root URL") },
                    placeholder = { Text(defaultUrl) },
                    singleLine = true,
                    isError = error != null,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                )
                FieldErrorText(error)
            }

            BrandButton(
                text = "Save server",
                onClick = {
                    val normalized = AppPreferences.normalizeServerUrl(input)
                    if (normalized == null) {
                        error = "Enter a valid http:// or https:// address"
                    } else {
                        onSave(normalized)
                    }
                },
            )

            if (currentUrl != defaultUrl) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
                    OutlinedButton(onClick = { onSave(null) }) {
                        Text("Reset to default ($defaultUrl)")
                    }
                }
            }
        }
    }
}
