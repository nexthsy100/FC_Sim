@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title FC_Sim Failed Match Tests - Serial Recheck

set "PROJECT=%~dp0.."
for %%I in ("%PROJECT%") do set "PROJECT=%%~fI"
set "LOG=%PROJECT%\Log\failed_match_tests_serial.txt"
set "STAGE=INITIALIZE"
set "EXIT_CODE=1"
set "CAUSE=Not started"
set /a TOTAL=30
set /a INDEX=0
set /a PASSED=0
set /a FAILED=0

cd /d "%PROJECT%"
if errorlevel 1 (
  set "STAGE=ENTER_PROJECT"
  set "CAUSE=Could not resolve the repository root from this script location"
  goto :failed
)
if not exist "%PROJECT%\Log" mkdir "%PROJECT%\Log"
if exist "%LOG%" del "%LOG%" >nul 2>&1

echo [0%%] FC_Sim serial recheck of the 30 previously failing Open Football tests
echo [INFO] PROJECT=%PROJECT%
echo [INFO] LOG=%LOG%

set "STAGE=CHECK_TOOLCHAIN"
where cargo >nul 2>&1
if errorlevel 1 (
  set "CAUSE=Rust Cargo was not found in PATH"
  goto :failed
)

echo [10%%] STAGE=VERIFY_TEST_SOURCES
findstr /C:"restart_taker_speed_boost_only_applies_during_fetch_and_carry" "%PROJECT%\vendor\open-football\src\core\src\match\engine\player\state.rs" >nul
if errorlevel 1 (
  set "CAUSE=Expected restart taker speed test is missing; pull the latest balance/match-balance branch"
  goto :failed
)

echo [15%%] STAGE=RUN_PREVIOUS_FAILURES_SERIAL
echo [INFO] Each test is launched separately with one test thread. Failures do not stop the remaining checks.
> "%LOG%" echo FC_Sim serial recheck started
>> "%LOG%" echo Project=%PROJECT%
>> "%LOG%" echo Previously failing tests=%TOTAL%

for %%T in (
a_tackled_carrier_presses_the_new_owner_and_the_pressure_counts
the_runners_marker_steps_past_him_with_the_line
a_free_kick_is_struck_or_played_and_never_carried
the_charge_survives_the_ball_going_into_the_net
a_goal_at_the_whistle_still_restarts_cleanly
a_goal_leaves_the_ball_in_the_net_not_on_the_line
after_the_change_of_ends_an_own_goal_is_still_one_and_a_goal_still_a_goal
somebody_goes_and_fetches_the_ball_out_of_the_goal
the_ball_is_left_in_the_net_long_enough_to_be_worth_watching
the_ball_is_picked_out_of_the_net_rather_than_snapping_into_his_hands
the_beaten_keeper_does_not_stroll_off_the_instant_it_goes_in
the_celebration_does_not_touch_the_match_rng
the_restart_lands_at_the_end_of_the_dead_ball_window_not_the_start
the_scorer_wheels_away_and_his_team_mates_chase_him
the_count_runs_from_the_catch_not_from_getting_up
a_save_held_on_his_feet_is_gathered_then_held
a_counter_is_released_within_a_second_of_control
with_nobody_free_he_goes_long_before_the_count
a_committed_dive_reaches_only_his_spread
a_keeper_on_the_floor_reaches_only_a_low_ball_at_his_body
an_organised_line_steps_up_together_and_leaves_the_runner_offside
a_defenders_touch_on_a_shot_heading_on_frame_marks_the_shot
a_save_that_goes_in_off_the_keeper_is_the_shooters_goal
a_shot_on_target_deflected_in_is_the_shooters_goal
an_attackers_touch_last_is_his_goal_not_an_own_goal
a_wasted_throw_in_is_held_as_delay_and_given_back
an_indirect_free_kick_touched_by_a_second_player_can_score
a_nervous_marker_is_late_to_more_runs
corners_bring_shots_without_the_keeper_owning_the_box
a_real_match_kicks_off_with_a_pass
) do (
  set /a INDEX+=1
  set /a PERCENT=15+(!INDEX!*80/%TOTAL%)
  echo [!PERCENT!%%] [!INDEX!/%TOTAL%] TEST=%%T
  >> "%LOG%" echo.
  >> "%LOG%" echo [RUN !INDEX!/%TOTAL%] %%T
  cargo test --locked --manifest-path "%PROJECT%\vendor\open-football\Cargo.toml" -p core --lib %%T -- --test-threads=1 >> "%LOG%" 2>&1
  set "TEST_EXIT=!ERRORLEVEL!"
  if "!TEST_EXIT!"=="0" (
    set /a PASSED+=1
    echo [PASS] %%T
    >> "%LOG%" echo [RESULT] PASS %%T
  ) else (
    set /a FAILED+=1
    echo [FAIL] %%T EXIT_CODE=!TEST_EXIT!
    >> "%LOG%" echo [RESULT] FAIL EXIT_CODE=!TEST_EXIT! %%T
  )
)

echo.
echo [100%%] SERIAL RECHECK COMPLETE
echo [SUMMARY] TOTAL=%TOTAL% PASSED=!PASSED! FAILED=!FAILED!
>> "%LOG%" echo.
>> "%LOG%" echo [SUMMARY] TOTAL=%TOTAL% PASSED=!PASSED! FAILED=!FAILED!

if not "!FAILED!"=="0" (
  set "STAGE=SERIAL_RECHECK_RESULTS"
  set "EXIT_CODE=1"
  set "CAUSE=One or more previously failing tests still fail when run individually with one test thread"
  goto :failed
)

echo [PASS] All 30 previously failing tests passed individually.
echo [INFO] No match simulation was started. No DLL was built or copied.
echo [INFO] LOG=%LOG%
exit /b 0

:failed
echo.
echo [ERROR] STAGE=!STAGE!
echo [ERROR] EXIT_CODE=!EXIT_CODE!
echo [ERROR] CAUSE=!CAUSE!
echo [ERROR] LOG=%LOG%
if exist "%LOG%" (
  echo [ERROR] LOG_TAIL:
  powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 60"
)
exit /b 1
