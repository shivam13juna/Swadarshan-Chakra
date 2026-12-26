import Foundation

/// A small assertion runner so these deterministic checks also run on Macs with only CLT.
enum Check {
    static var failures = 0
    static var assertions = 0

    private static func record(_ passes: Bool, _ message: String, file: StaticString, line: UInt) {
        assertions += 1
        if !passes {
            failures += 1
            fputs("FAIL \(file):\(line): \(message)\n", stderr)
        }
    }

    static func equal<T: Equatable>(_ value: T, _ expected: T, file: StaticString = #filePath, line: UInt = #line) {
        record(value == expected, "Expected \(expected), got \(value)", file: file, line: line)
    }
    static func equal(_ value: Double, _ expected: Double, accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
        record(abs(value - expected) <= accuracy, "Expected \(expected) ± \(accuracy), got \(value)", file: file, line: line)
    }
    static func isTrue(_ value: Bool, file: StaticString = #filePath, line: UInt = #line) {
        record(value, "Expected true", file: file, line: line)
    }
    static func isFalse(_ value: Bool, file: StaticString = #filePath, line: UInt = #line) {
        record(!value, "Expected false", file: file, line: line)
    }
    static func isNil<T>(_ value: T?, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        record(value == nil, "Expected nil. \(message)", file: file, line: line)
    }
    static func notNil<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) {
        record(value != nil, "Expected a value", file: file, line: line)
    }
    static func lessThan<T: Comparable>(_ value: T, _ maximum: T, file: StaticString = #filePath, line: UInt = #line) {
        record(value < maximum, "Expected \(value) < \(maximum)", file: file, line: line)
    }
    static func throwsError<T>(_ expression: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line) {
        do {
            _ = try expression()
            record(false, "Expected an error", file: file, line: line)
        } catch {
            record(true, "", file: file, line: line)
        }
    }
}

@main
enum CoreCheckRunner {
    static func main() {
        let suite = SessionEngineTests()
        let history = PracticeHistoryTests()
        let cases: [(String, () throws -> Void)] = [
            ("Account sync revisions, tombstones and boundaries", PracticeSyncTests().revisionsAndAccountBoundaries),
            ("Per-step durations and automatic totals", suite.testPerStepDurationsAndAutomaticTotals),
            ("Input validation", suite.testValidationRejectsOutOfRangeAndNonWholeInputs),
            ("Automatic cycles and completion", suite.testAllAutomaticSessionsFinishAtPlannedActiveTime),
            ("End after this cycle keeps the original pace", suite.testEndingAfterCurrentCycleKeepsTheOriginalPace),
            ("End after this cycle resumes the same step", suite.testEndingAfterCycleResumesTheSameStepAndCountsPausesByMode),
            ("Scheduled end through cards, going back and confirmation", suite.testScheduledEndSurvivesCardsGoingBackAndConfirmation),
            ("Scheduled end cancellation, reset and boundaries", suite.testScheduledEndCancellationResetAndBoundaryGuards),
            ("Space discards only current time", suite.testSpaceDiscardsOnlyCurrentStageRemainder),
            ("Step progress", suite.testProgressIsTheShareOfTheStepPracticed),
            ("Stage 5 and manual completion", suite.testStageFiveCountsCycleAndFinalManualAdvanceCompletes),
            ("Key repeat", suite.testKeyRepeatNeverAdvances),
            ("Timer then Space at boundary", suite.testAutomaticThenSpaceAtSameBoundaryIsOneTransition),
            ("Space then timer at boundary", suite.testSpaceThenTimerAtSameBoundaryIsOneTransition),
            ("Space on expired stage", suite.testSpaceOnExpiredStageConsumesOnlyExpiration),
            ("Queued stale event", suite.testQueuedKeyFromPriorStageIsIgnored),
            ("Distinct quick presses", suite.testDistinctQuickPhysicalPressesStillWork),
            ("Pause and exact resume", suite.testPauseKeepsTheStepTimeAndResumesExactly),
            ("Paused time counts while present", suite.testPausedTimeCountsAsPracticeOnlyWhilePresent),
            ("Unobserved time gap", suite.testLongUnobservedGapPausesWithoutUnattendedProgress),
            ("Space after stall", suite.testSpaceAfterLongStallAlsoPauses),
            ("Pause at deadline", suite.testPauseAtDeadlineNeverAdvancesUntilResumed),
            ("Confirmed restart", suite.testRestartNeedsConfirmationAndResetsAllProgress),
            ("Cancel running confirmation", suite.testCancelRunningConfirmationResumesWithoutCountingDialogTime),
            ("Cancel paused confirmation", suite.testCancelPausedConfirmationRemainsPaused),
            ("Absence during confirmation", suite.testLeavingWhileConfirmingPreventsAutomaticResumeOnCancel),
            ("Confirmed end and quit", suite.testEndAndQuitClearSessionOnlyAfterConfirmation),
            ("Ready and complete guards", suite.testReadyAndCompleteIgnoreSpaceAndTimer),
            ("A finished practice again", suite.testAFinishedPracticeBeginsAgainWithItsOwnSettings),
            ("Actual time with mixed advances", suite.testMixedManualAndAutomaticTimeMatchesOnlyPracticedTime),
            ("Clock jitter and bounds", suite.testJitterAndBackwardClockCannotMakeNegativeTime),
            ("Explicit artwork mapping", suite.testAssetMapPreservesOwnerOrderAndLabels),
            ("Duration formatting", suite.testDisplayFormattingRoundsCountdownUpAndPracticeDown),
            ("Legacy preference migration", suite.testLegacyPreferencesKeepTheSamePace),
            ("Per-step preference persistence", suite.testPerStepPreferencesRoundTripAndTakePrecedence),
            ("Invalid preference fallback", suite.testMissingAndInvalidPreferencesUseSensibleDefaults),
            ("Freestyle is the default, once", suite.testFreestyleIsTheDefaultOnce),
            ("Total time shared by every step", suite.testTotalTimeIsSharedEquallyByEveryStep),
            ("Total time validation", suite.testTotalTimeValidation),
            ("Switching timing mode", suite.testSwitchingTimingModeKeepsThePractice),
            ("Total time session length", suite.testTotalTimeSessionFinishesAtTheEnteredTotal),
            ("Cycle title cards", suite.testEveryCycleOpensWithATitleCardOutsidePracticeTime),
            ("Cards between steps", suite.testEveryLaterStepOpensWithACardOutsidePracticeTime),
            ("Time for each step", suite.testTimeIsRecordedForEachStepOfEachCycle),
            ("Space on a title card", suite.testSpaceOnTitleCardBeginsFirstStepOnly),
            ("Title card boundary", suite.testTitleCardEndAndSpaceAtSameBoundaryIsOneTransition),
            ("Pause on a title card", suite.testPausingOnTitleCardKeepsTheFullFirstStep),
            ("Total time preferences", suite.testTotalTimePreferencesRoundTripAndFallBack),
            ("Freestyle has no timer", suite.testFreestyleHasNoTimer),
            ("Freestyle steps", suite.testFreestyleStepsLastUntilThePractitionerMovesOn),
            ("Freestyle pauses never count", suite.testFreestylePausesNeverCountAsPractice),
            ("Freestyle preferences", suite.testFreestylePreferencesKeepTheTimeLastEntered),
            ("Freestyle cycles have no number to plan", suite.testFreestyleCyclesHaveNoNumberToPlan),
            ("Freestyle cycles go on until they are ended", suite.testFreestyleCyclesGoOnUntilTheyAreEnded),
            ("Freestyle cycles end between cycles, losing nothing", suite.testFreestyleCyclesEndBetweenCyclesLosingNothing),
            ("Freestyle cycles stop at the most a practice holds", suite.testFreestyleCyclesStopAtTheMostAPracticeHolds),
            ("Freestyle cycles preferences", suite.testFreestyleCyclesPreferencesKeepTheNumberLastEntered),
            ("Space from a pause resumes and moves on", suite.testSpaceFromAPauseResumesAndMovesOn),
            ("Going back gives a step a fresh sitting", suite.testGoingBackGivesTheStepAFreshSitting),
            ("Going back across a cycle", suite.testGoingBackAcrossACycleUndoesItsCompletion),
            ("Going back only where there is a step before", suite.testGoingBackOnlyWhereThereIsAStepBefore),
            ("Going back as a step ends, and after a gap", suite.testGoingBackAsAStepEndsAndAfterAGap),
            ("History: calendar days", history.testCalendarDays),
            ("History: practice times", history.testPracticeTimes),
            ("History: reading the shared backup", history.testReadingTheSharedBackup),
            ("History: insights from the shared backup", history.testInsightsFromTheSharedBackup),
            ("History: an empty history", history.testAnEmptyHistory),
            ("History: streaks", history.testStreaks),
            ("History: weekly cycle average", history.testWeeklyCycleAverage),
            ("History: charts by day, week and month", history.testCharts),
            ("History: trend lines, recent days counting most", history.testTrendLines),
            ("History: the time a cycle takes, week by week", history.testPacePerCycle),
            ("History: where the time goes, step by step", history.testWhereTheTimeGoes),
            ("History: personal bests", history.testPersonalBests),
            ("History: this month beside last month", history.testThisMonthAndLast),
            ("History: a lifetime's practice", history.testLifetime),
            ("History: a year at a glance", history.testAYearAtAGlance),
            ("History: how long sittings run, by part of the day", history.testPartsOfTheDay),
            ("History: each step's time, over the whole practice", history.testStepsOverTime),
            ("History: each cycle's step times", history.testEachCyclesStepTimes),
            ("History: manually added practices", history.testManuallyAddedPractices),
            ("History: merging another device's practices", history.testMergingAnotherDevicesPractices),
            ("History: an import leaves out the same sitting kept twice", history.testImportLeavesOutTheSameSittingKeptTwice),
            ("History: writing and reading a backup", history.testWritingAndReadingABackup),
            ("History: files that aren't backups", history.testFilesThatArentBackups),
            ("History: practices from the engine", history.testPracticesFromTheEngine),
            ("History: unfinished cycles never enter totals", history.testUnfinishedCyclesNeverEnterHistory),
            ("History: freestyle cycles", history.testFreestyleCyclesInHistory),
            ("History: words and numbers", history.testWordsAndNumbers)
        ]
        for (name, test) in cases {
            let previous = Check.failures
            do { try test() } catch { Check.failures += 1; fputs("FAIL \(name): \(error)\n", stderr) }
            print("\(Check.failures == previous ? "PASS" : "FAIL") \(name)")
        }
        print("\(cases.count) checks · \(Check.assertions) assertions · \(Check.failures) failures")
        exit(Check.failures == 0 ? 0 : 1)
    }
}
