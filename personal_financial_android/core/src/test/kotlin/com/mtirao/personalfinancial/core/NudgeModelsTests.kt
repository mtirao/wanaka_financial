package com.mtirao.personalfinancial.core

import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.NudgeGoalDraft
import com.mtirao.personalfinancial.core.model.NudgeTriggerTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.util.Locale

class NudgeModelsTests {
    @Test
    fun triggerTimeFormattingAndGoalDraftValidation() {
        val trigger = NudgeTriggerTime(day = "Friday", hour = 18, minute = 30)
        assertEquals(DayOfWeek.FRIDAY, trigger.dayOfWeek)
        assertEquals("18:30", trigger.formattedTime)
        assertEquals("Friday at 18:30", trigger.displaySchedule)

        val valid = NudgeGoalDraft(
            goalName = "Japan Trip",
            targetText = "3000",
            currentText = "450.50",
            currency = "USD",
            targetCategories = setOf(ExpenseCategory.DINING, ExpenseCategory.SHOPPING),
        ).validate(Locale.US)
        assertTrue(valid.isSuccess)
        assertEquals(listOf(ExpenseCategory.DINING, ExpenseCategory.SHOPPING), valid.getOrThrow().targetCategories)

        val invalid = NudgeGoalDraft(
            goalName = "",
            targetText = "0",
            currentText = "-5",
            targetCategories = emptySet(),
        ).validate(Locale.US)
        assertTrue(invalid.isFailure)
    }
}
