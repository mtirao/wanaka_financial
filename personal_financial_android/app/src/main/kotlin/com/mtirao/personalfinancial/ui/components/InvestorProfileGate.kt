package com.mtirao.personalfinancial.ui.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.GppMaybe
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.core.model.InvestorProfile
import com.mtirao.personalfinancial.core.model.InvestorProfilePolicy
import com.mtirao.personalfinancial.core.model.InvestorProfileStanding
import com.mtirao.personalfinancial.ui.theme.StatusOrange

sealed interface GateReason {
    data object Missing : GateReason
    data class Expired(val lastAssessedAt: String) : GateReason
}

@Composable
fun InvestorProfileBanner(
    standing: InvestorProfileStanding,
    profile: InvestorProfile?,
    onOpenAssessment: () -> Unit,
    modifier: Modifier = Modifier,
) {
    if (standing != InvestorProfileStanding.MISSING &&
        standing != InvestorProfileStanding.EXPIRED &&
        standing != InvestorProfileStanding.DUE_SOON
    ) {
        return
    }

    val dueLabel = profile?.let { InvestorProfilePolicy.formatReviewDate(it.reviewDueAt) }.orEmpty()
    val (title, subtitle, icon) = when (standing) {
        InvestorProfileStanding.MISSING -> Triple(
            "Complete your investor profile",
            "Required before adding assets, debts, expenses, or shopping items.",
            Icons.Rounded.GppMaybe,
        )
        InvestorProfileStanding.EXPIRED -> Triple(
            "Yearly investor profile review overdue",
            "Review was due $dueLabel. Retake the assessment to keep adding data.",
            Icons.Rounded.GppMaybe,
        )
        InvestorProfileStanding.DUE_SOON -> Triple(
            "Investor profile review due $dueLabel",
            "Retake the quick assessment within ${InvestorProfilePolicy.REVIEW_REMINDER_DAYS} days.",
            Icons.Rounded.Schedule,
        )
        else -> return
    }

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .clickable(onClick = onOpenAssessment),
        shape = RoundedCornerShape(12.dp),
        color = StatusOrange.copy(alpha = 0.13f),
    ) {
        Row(
            modifier = Modifier.padding(12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(icon, contentDescription = null, tint = StatusOrange, modifier = Modifier.size(22.dp))
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = StatusOrange,
                )
                Text(
                    text = subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Icon(
                Icons.AutoMirrored.Rounded.ArrowForward,
                contentDescription = "Open assessment",
                tint = StatusOrange,
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
fun InvestorProfileGateDialog(
    reason: GateReason,
    onDismiss: () -> Unit,
    onGoToAssessment: () -> Unit,
) {
    val title = when (reason) {
        is GateReason.Expired -> "Time to review your investor profile"
        GateReason.Missing -> "Complete your investor profile first"
    }
    val actionTitle = when (reason) {
        is GateReason.Expired -> "Review it now"
        GateReason.Missing -> "Take the assessment"
    }
    val message = when (reason) {
        is GateReason.Expired -> {
            val date = InvestorProfilePolicy.formatReviewDate(reason.lastAssessedAt)
            "Your last assessment was on $date, more than a year ago. Your investor profile is reviewed once a year: retake the assessment to keep adding information."
        }
        GateReason.Missing ->
            "Your investor profile comes first: answer eight quick questions about your finances and your comfort with risk before adding assets, debts or expenses."
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = { Text(message) },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Not now") }
        },
        confirmButton = {
            Button(onClick = onGoToAssessment) { Text(actionTitle) }
        },
    )
}
