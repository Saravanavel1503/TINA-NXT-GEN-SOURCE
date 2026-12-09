@echo off
REM ============================================================================
REM Toolbase Build Trigger Script
REM ============================================================================
REM Usage: tbcon_build.bat <PVER_PATH> [BUILD_OPTION] [BUILD_SYSTEM]
REM Example: tbcon_build.bat "C:\path\to\pver" 1 BCT
REM ============================================================================
REM BUILD_OPTIONS:
REM   1 - Full Build (Phase1 + MDGB)
REM   2 - Phase1 only (BCT: ecu.worx -bct rebuild | ISOLAR: ecu.worx -bsw rebuild)
REM   3 - MDGB only (mdgb --rebuild)
REM ============================================================================
REM BUILD_SYSTEM (from PRJ_WORKBENCH_VERSION in medc17_tools.ini):
REM   BCT    - version < 2023 -> Phase1 = ecu.worx -bct rebuild (default)
REM   ISOLAR - version >= 2023 -> Phase1 = ecu.worx -bsw rebuild (ABACUS)
REM MDGB always runs as phase 2 for the "full" option, for both systems.
REM ============================================================================

:: Set size of DOS Windows
MODE CON LINES=68

:: Set the pver path from argument
set PVER_PATH=%~1
if "%PVER_PATH%"=="" (
    echo ERROR: PVER_PATH argument is required!
    echo Usage: tbcon_build.bat "C:\path\to\pver" [1/2/3] [BCT/ISOLAR]
    pause
    exit /b 1
)

:: Set build option (default to 1 - Full Build)
set BUILD_OPT=%2
if "%BUILD_OPT%"=="" set BUILD_OPT=1

:: Set build system (default to BCT)
set BUILD_SYSTEM=%3
if "%BUILD_SYSTEM%"=="" set BUILD_SYSTEM=BCT

:: Phase1 command/name depends on build system
if /I "%BUILD_SYSTEM%"=="ISOLAR" (
    set PHASE1_NAME=ABACUS
    set PHASE1_CMD=ecu.worx -bsw rebuild
) else (
    set PHASE1_NAME=BCT
    set PHASE1_CMD=ecu.worx -bct rebuild
)

:: Check if PVER path exists
if not exist "%PVER_PATH%" (
    echo ERROR: PVER_PATH does not exist: %PVER_PATH%
    pause
    exit /b 1
)

:: Change to PVER path
cd /d "%PVER_PATH%"

:: Check if this is a valid PVER directory
if not exist medc17_tools.ini (
    echo ERROR: Not a valid PVER directory - medc17_tools.ini not found
    echo Path: %PVER_PATH%
    pause
    exit /b 1
)

:: Get PVER name
FOR %%i IN (.) DO SET PST_NAME=%%~ni

:: Generate log file name with timestamp
set STD=%time:~0,2%
if %STD% LSS 10 set STD=0%STD: =%
set SWBUILD_FILE=mdgb_%date:~-4%-%date:~-7,2%-%date:~-10,2%--%STD%-%time:~3,2%-%time:~6,2%

:: Set title
TITLE Toolbase Build - %PST_NAME%

echo ============================================
echo Toolbase Build Trigger
echo ============================================
echo.
echo PVER Path    : %PVER_PATH%
echo PVER Name    : %PST_NAME%
echo Build System : %BUILD_SYSTEM% (Phase1: %PHASE1_NAME%)
echo Build Option : %BUILD_OPT%
echo Log File     : %SWBUILD_FILE%
echo.

:: Check if toolbase exists
if not exist C:\toolbase (
    echo ERROR: Toolbase not found at C:\toolbase
    pause
    exit /b 1
)

echo Toolbase configuration found.
echo.

:: Initialize toolbase for project
echo Initializing toolbase for prj_medc17...
call texec prj_medc17

:: Change back to PVER path
cd /d "%PVER_PATH%"

:: Check for inofficial/patch sources - not allowed in series PVER
if exist "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\*inofficial_sources*" GOTO INOFF
if exist "%PVER_PATH%\Conf\__GLOBAL\*inofficial_sources*" GOTO INOFF
GOTO NOIS

:INOFF
color E0
echo ***************************************************************************
echo *** Inofficial source or patch sources exist in PVER                    ***
echo *** It is not allowed in series PVER                                    ***
echo *** Before start the Build please extract container over the PVER       ***
echo ***************************************************************************
pause

:NOIS
:: Set window color to green (build starting)
color A0

:: Jump to selected build option
if %BUILD_OPT%==1 GOTO OPT_FULL
if %BUILD_OPT%==2 GOTO OPT_PHASE1
if %BUILD_OPT%==3 GOTO OPT_MDGB

echo ERROR: Invalid build option: %BUILD_OPT% (use 1, 2, or 3)
pause
exit /b 1

::***********************************************************************************************************************
:: Option 1: Full Build (Phase1 + MDGB)
::***********************************************************************************************************************
:OPT_FULL
TITLE Full Build - %PST_NAME%
echo.
echo ***********************************************************************
echo FULL BUILD: %PHASE1_NAME% + MDGB
echo Current project: %PVER_PATH%
echo ***********************************************************************
echo.

call :RUN_PHASE1
if not "%PHASE1_OK%"=="1" GOTO PHASE1_FAILED

color 2F
echo.
echo ***********************************************************************
echo %PHASE1_NAME% BUILD SUCCESSFUL
echo ***********************************************************************
echo.
echo Waiting 5 minutes before MDGB...
color A0
timeout /T 300 /nobreak

echo.
echo Starting MDGB rebuild...
call mdgb --rebuild --log=%SWBUILD_FILE%_rebuild.log

:: Check MDGB success - verify hex file exists (following start_mdgb.bat logic)
if not exist "%PVER_PATH%\_bin\swb\*.hex" GOTO MDGB_FAILED
GOTO BUILD_DONE

::***********************************************************************************************************************
:: Option 2: Phase1 Only (BCT or ABACUS depending on BUILD_SYSTEM)
::***********************************************************************************************************************
:OPT_PHASE1
TITLE %PHASE1_NAME% Build - %PST_NAME%
echo.
echo ***********************************************************************
echo %PHASE1_NAME% BUILD (%PHASE1_CMD%)
echo Current project: %PVER_PATH%
echo ***********************************************************************
echo.

call :RUN_PHASE1
if not "%PHASE1_OK%"=="1" GOTO PHASE1_FAILED

color 2F
echo.
echo ***********************************************************************
echo %PHASE1_NAME% BUILD SUCCESSFUL
echo ***********************************************************************
GOTO END

::***********************************************************************************************************************
:: Option 3: MDGB Only
::***********************************************************************************************************************
:OPT_MDGB
TITLE MDGB Build - %PST_NAME%
echo.
echo ***********************************************************************
echo MDGB BUILD (mdgb --rebuild)
echo Current project: %PVER_PATH%
echo ***********************************************************************
echo.

call mdgb --rebuild --log=%SWBUILD_FILE%_rebuild.log

:: Check MDGB success - verify hex file exists (following start_mdgb.bat logic)
if not exist "%PVER_PATH%\_bin\swb\*.hex" GOTO MDGB_FAILED
GOTO BUILD_DONE

::***********************************************************************************************************************
:: RUN_PHASE1 - runs pre-hooks, Phase1 build command, post-hooks (on success)
:: Sets PHASE1_OK=1 on success, 0 on failure
::***********************************************************************************************************************
:RUN_PHASE1
:: Pre-build hooks (BCT and ABACUS variants, executed if present)
if exist "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\pre_bct.bat" (
    echo pre_bct.bat detected - executing before %PHASE1_NAME%...
    call "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\pre_bct.bat"
)
if exist "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\pre_abacus.bat" (
    echo pre_abacus.bat detected - executing before %PHASE1_NAME%...
    call "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\pre_abacus.bat"
)

echo Starting %PHASE1_NAME%...
call %PHASE1_CMD%
set PHASE1_ERR=%ERRORLEVEL%

call :CHECK_PHASE1
if not "%PHASE1_OK%"=="1" exit /b 0

:: Post-build hooks (only run after a successful Phase1)
if exist "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\post_bct.bat" (
    echo post_bct.bat detected - executing after %PHASE1_NAME%...
    call "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\post_bct.bat"
)
if exist "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\post_abacus.bat" (
    echo post_abacus.bat detected - executing after %PHASE1_NAME%...
    call "%PVER_PATH%\TOOLCONF\ToolConfig\PVERTools\post_abacus.bat"
)
exit /b 0

::***********************************************************************************************************************
:: CHECK_PHASE1 - sets PHASE1_OK=1 on success, 0 on failure
:: BCT is verified via _out\Fls_Cfg.c, ISOLAR/ABACUS is verified via _out\rba_OsArSchedExtn_OsOverallConf.xml
::***********************************************************************************************************************
:CHECK_PHASE1
set PHASE1_OK=0
if /I "%BUILD_SYSTEM%"=="ISOLAR" (
    if exist "%PVER_PATH%\_out\rba_OsArSchedExtn_OsOverallConf.xml" set PHASE1_OK=1
) else (
    if exist "%PVER_PATH%\_out\Fls_Cfg.c" set PHASE1_OK=1
)
exit /b 0

::***********************************************************************************************************************
:: Phase1 Failed (BCT or ABACUS)
::***********************************************************************************************************************
:PHASE1_FAILED
color 4F
echo.
echo ***********************************************************************
echo ERROR: %PHASE1_NAME% FAILED 
echo ***********************************************************************
GOTO END

::***********************************************************************************************************************
:: MDGB Failed
::***********************************************************************************************************************
:MDGB_FAILED
color 4F
echo.
echo ***********************************************************************
echo ERROR: MDGB FAILED 
echo ***********************************************************************
GOTO END

::***********************************************************************************************************************
:: Build Done
::***********************************************************************************************************************
:BUILD_DONE
color 2F
echo.
echo ***********************************************************************
echo MDGB BUILD SUCCESSFUL
echo ***********************************************************************
echo.
echo Build completed! Log file: %SWBUILD_FILE%_rebuild.log
GOTO END

::***********************************************************************************************************************
:: End
::***********************************************************************************************************************
:END
echo.
echo Build process finished.
pause
