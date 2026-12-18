package com.mtirao.personalfinancial.ui.components

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.DirectionsBus
import androidx.compose.material.icons.automirrored.rounded.ReceiptLong
import androidx.compose.material.icons.automirrored.rounded.TrendingDown
import androidx.compose.material.icons.automirrored.rounded.TrendingUp
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.AccountBalanceWallet
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.ConfirmationNumber
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material.icons.rounded.CurrencyBitcoin
import androidx.compose.material.icons.rounded.DirectionsCar
import androidx.compose.material.icons.rounded.Error
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FitnessCenter
import androidx.compose.material.icons.rounded.Flight
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Inventory2
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.Restaurant
import androidx.compose.material.icons.rounded.School
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.ShoppingBag
import androidx.compose.material.icons.rounded.ShoppingCart
import androidx.compose.material.icons.rounded.VolunteerActivism
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.AssetCategory
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.ui.theme.BrandEmerald
import com.mtirao.personalfinancial.ui.theme.BrandGradient
import com.mtirao.personalfinancial.ui.theme.StatusRed
import com.mtirao.personalfinancial.ui.theme.formatPercent
import com.mtirao.personalfinancial.ui.theme.signedMoney
import com.mtirao.personalfinancial.ui.theme.tabular
import java.math.BigDecimal
import java.math.MathContext
import kotlin.math.abs

@Composable
fun BrandButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    isLoading: Boolean = false,
    loadingText: String = "Saving…",
    leadingIcon: ImageVector? = null,
) {
    val interactionSource = remember { MutableInteractionSource() }
    val pressed by interactionSource.collectIsPressedAsState()
    val scale by animateFloatAsState(targetValue = if (pressed && enabled) 0.98f else 1f, label = "brandBtnScale")

    Box(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 52.dp)
            .scale(scale)
            .alpha(if (enabled) 1f else 0.5f)
            .clip(RoundedCornerShape(14.dp))
            .background(BrandGradient)
            .clickable(
                enabled = enabled && !isLoading,
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick,
            )
            .padding(horizontal = 20.dp, vertical = 14.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (isLoading) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                CircularProgressIndicator(
                    modifier = Modifier.size(18.dp),
                    color = Color.White,
                    strokeWidth = 2.dp,
                )
                Text(
                    text = loadingText,
                    style = MaterialTheme.typography.titleMedium,
                    color = Color.White,
                )
            }
        } else {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (leadingIcon != null) {
                    Icon(leadingIcon, contentDescription = null, tint = Color.White, modifier = Modifier.size(20.dp))
                }
                Text(
                    text = text,
                    style = MaterialTheme.typography.titleMedium,
                    color = Color.White,
                )
            }
        }
    }
}

@Composable
fun ErrorBanner(
    message: String,
    modifier: Modifier = Modifier,
) {
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        color = MaterialTheme.colorScheme.error.copy(alpha = 0.11f),
    ) {
        Row(
            modifier = Modifier.padding(12.dp),
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(
                imageVector = Icons.Rounded.Error,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.error,
                modifier = Modifier.size(20.dp),
            )
            Text(
                text = message,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.error,
            )
        }
    }
}

@Composable
fun FieldErrorText(message: String?, modifier: Modifier = Modifier) {
    if (message != null) {
        Text(
            text = message,
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.error,
            modifier = modifier.padding(top = 4.dp),
        )
    }
}

@Composable
fun SectionCard(
    modifier: Modifier = Modifier,
    contentPadding: PaddingValues = PaddingValues(16.dp),
    content: @Composable () -> Unit,
) {
    Card(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.65f)),
        elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
    ) {
        Box(modifier = Modifier.padding(contentPadding)) {
            content()
        }
    }
}

fun ExpenseCategory.icon(): ImageVector = when (this) {
    ExpenseCategory.GROCERIES -> Icons.Rounded.ShoppingCart
    ExpenseCategory.DINING -> Icons.Rounded.Restaurant
    ExpenseCategory.TRANSPORTATION -> Icons.Rounded.DirectionsBus
    ExpenseCategory.ENTERTAINMENT -> Icons.Rounded.ConfirmationNumber
    ExpenseCategory.FITNESS -> Icons.Rounded.FitnessCenter
    ExpenseCategory.HOUSING -> Icons.Rounded.Home
    ExpenseCategory.UTILITIES -> Icons.Rounded.Bolt
    ExpenseCategory.HEALTH -> Icons.Rounded.Favorite
    ExpenseCategory.SHOPPING -> Icons.Rounded.ShoppingBag
    ExpenseCategory.EDUCATION -> Icons.Rounded.School
    ExpenseCategory.TRAVEL -> Icons.Rounded.Flight
    ExpenseCategory.OTHER -> Icons.Rounded.Inventory2
}

fun AssetCategory.icon(): ImageVector = when (this) {
    AssetCategory.CASH -> Icons.Rounded.AccountBalanceWallet
    AssetCategory.BANK_ACCOUNT -> Icons.Rounded.AccountBalance
    AssetCategory.EQUITY -> Icons.AutoMirrored.Rounded.TrendingUp
    AssetCategory.CRYPTO -> Icons.Rounded.CurrencyBitcoin
    AssetCategory.RETIREMENT -> Icons.Rounded.Shield
    AssetCategory.REAL_ESTATE -> Icons.Rounded.Home
    AssetCategory.VEHICLE -> Icons.Rounded.DirectionsCar
    AssetCategory.OTHER -> Icons.Rounded.Inventory2
    AssetCategory.MORTGAGE -> Icons.Rounded.Key
    AssetCategory.CAR_LOAN -> Icons.Rounded.DirectionsCar
    AssetCategory.PERSONAL_LOAN -> Icons.Rounded.VolunteerActivism
    AssetCategory.CREDIT_CARD -> Icons.Rounded.CreditCard
    AssetCategory.STUDENT_LOAN -> Icons.Rounded.School
    AssetCategory.OTHER_DEBT -> Icons.AutoMirrored.Rounded.ReceiptLong
}

@Composable
fun CategoryIcon(
    category: ExpenseCategory,
    size: Dp = 40.dp,
    tint: Color = MaterialTheme.colorScheme.onSurfaceVariant,
    containerColor: Color = MaterialTheme.colorScheme.surfaceVariant,
) {
    Box(
        modifier = Modifier
            .size(size)
            .clip(RoundedCornerShape(11.dp))
            .background(containerColor),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = category.icon(),
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(size * 0.5f),
        )
    }
}

@Composable
fun AssetCategoryIcon(
    category: AssetCategory,
    large: Boolean = false,
) {
    val side = if (large) 56.dp else 40.dp
    val corner = if (large) 16.dp else 11.dp
    Box(
        modifier = Modifier
            .size(side)
            .clip(RoundedCornerShape(corner))
            .background(MaterialTheme.colorScheme.surfaceVariant),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = category.icon(),
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(if (large) 26.dp else 20.dp),
        )
    }
}

@Composable
fun ChangeBadge(
    current: BigDecimal,
    previous: BigDecimal?,
    currency: String,
    showAmount: Boolean = false,
    positiveIsGood: Boolean = true,
) {
    if (previous == null) {
        Text(
            text = "First value",
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        return
    }
    val delta = current.subtract(previous)
    val cmp = delta.compareTo(BigDecimal.ZERO)
    val isUp = cmp > 0
    val isDown = cmp < 0
    val good = if (positiveIsGood) isUp else isDown
    val ratio = if (previous.compareTo(BigDecimal.ZERO) != 0) {
        delta.divide(previous.abs(), MathContext.DECIMAL128).toDouble()
    } else {
        null
    }
    val pctText = ratio?.let { formatPercent(it, signed = true) }
    val label = when {
        showAmount && pctText != null -> "${delta.signedMoney(currency)} · $pctText"
        showAmount -> delta.signedMoney(currency)
        else -> pctText ?: delta.signedMoney(currency)
    }
    val fg = when {
        cmp == 0 -> MaterialTheme.colorScheme.onSurfaceVariant
        good -> BrandEmerald
        else -> StatusRed
    }
    val bg = when {
        cmp == 0 -> MaterialTheme.colorScheme.surfaceVariant
        good -> BrandEmerald.copy(alpha = 0.13f)
        else -> StatusRed.copy(alpha = 0.13f)
    }
    val icon = when {
        isUp -> Icons.AutoMirrored.Rounded.TrendingUp
        isDown -> Icons.AutoMirrored.Rounded.TrendingDown
        else -> Icons.Rounded.Remove
    }

    Surface(
        shape = CircleShape,
        color = bg,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            Icon(icon, contentDescription = null, tint = fg, modifier = Modifier.size(13.dp))
            Text(
                text = label,
                style = MaterialTheme.typography.labelMedium.tabular(),
                color = fg,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
fun EmptyStateView(
    icon: ImageVector,
    title: String,
    description: String,
    primaryActionLabel: String? = null,
    onPrimaryAction: (() -> Unit)? = null,
    secondaryActionLabel: String? = null,
    onSecondaryAction: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = 36.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .size(56.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(28.dp),
            )
        }
        Text(
            text = title,
            style = MaterialTheme.typography.titleLarge,
            textAlign = TextAlign.Center,
        )
        Text(
            text = description,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        if (primaryActionLabel != null && onPrimaryAction != null) {
            Spacer(Modifier.height(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Button(
                    onClick = onPrimaryAction,
                    colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary),
                ) {
                    Text(primaryActionLabel)
                }
                if (secondaryActionLabel != null && onSecondaryAction != null) {
                    androidx.compose.material3.OutlinedButton(onClick = onSecondaryAction) {
                        Text(secondaryActionLabel)
                    }
                }
            }
        }
    }
}
