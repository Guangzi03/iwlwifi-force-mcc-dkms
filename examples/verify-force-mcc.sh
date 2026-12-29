#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only OR BSD-3-Clause
##
# @file verify-force-mcc.sh
# @brief Read-only verification helper for the iwlwifi-force-mcc-dkms package.
#
# Collects kernel, DKMS, module parameter and regulatory-domain status without
# modifying the system. Intended for post-install checks and issue reports.
# @note No root privileges required; all commands are read-only.
##

# @brief Minimum acceptable pass count for a full verification (tunable).
readonly VERIFY_MIN_CHECKS=4
# @brief Path to the modprobe configuration file installed by the package (tunable).
readonly VERIFY_MODPROBE_CONF="/etc/modprobe.d/iwlwifi-force-mcc.conf"
# @brief Default country code used for the hints section (tunable).
readonly VERIFY_EXPECTED_COUNTRY="CN"

## @brief Print a section header.
#  @param[in] section_title Human-readable title of the section.
print_section() {
    local section_title="$1"
    printf '\n=== %s ===\n' "${section_title}"
}

## @brief Report the outcome of a single check.
#  @param[in] check_label Short label of the check.
#  @param[in] check_ok    "yes" when the check passed, otherwise "no".
report_check() {
    local check_label="$1"
    local check_ok="$2"
    if [ "${check_ok}" = "yes" ]; then
        printf '[OK]   %s\n' "${check_label}"
    else
        printf '[INFO] %s\n' "${check_label}"
    fi
}

## @brief Main verification routine.
#  @return 0 on completion (informational; verify output manually).
main() {
    local running_kernel
    local parameter_value
    local module_filename
    local dkms_line
    local regdomain_line
    local passed_checks=0

    running_kernel="$(uname -r)"

    print_section "Kernel & Headers"
    printf 'Running kernel : %s\n' "${running_kernel}"
    if [ -d "/usr/lib/modules/${running_kernel}/build" ]; then
        printf 'Kernel headers : present\n'
    else
        printf 'Kernel headers : MISSING (install linux-headers)\n'
    fi

    print_section "DKMS Status"
    dkms_line="$(dkms status 2>/dev/null | grep 'iwlwifi-force-mcc' || true)"
    if [ -n "${dkms_line}" ]; then
        printf '%s\n' "${dkms_line}"
        case "${dkms_line}" in
            *": installed"*) report_check "DKMS installed" "yes"; passed_checks=$((passed_checks + 1)) ;;
            *)               report_check "DKMS installed" "no" ;;
        esac
    else
        printf 'No iwlwifi-force-mcc entry found\n'
        report_check "DKMS installed" "no"
    fi

    print_section "Loaded Module Origin"
    module_filename="$(modinfo -F filename iwlwifi 2>/dev/null || true)"
    printf 'iwlwifi.ko     : %s\n' "${module_filename:-not available}"
    case "${module_filename}" in
        *"/updates/dkms/"*) report_check "DKMS module selected" "yes"; passed_checks=$((passed_checks + 1)) ;;
        *)                  report_check "DKMS module selected" "no" ;;
    esac

    print_section "force_mcc Parameter"
    parameter_value="$(cat /sys/module/iwlwifi/parameters/force_mcc 2>/dev/null || true)"
    printf 'Active value   : %s\n' "${parameter_value:-<unset or module not loaded>}"
    if [ -n "${parameter_value}" ]; then
        report_check "force_mcc active" "yes"; passed_checks=$((passed_checks + 1))
    else
        report_check "force_mcc active" "no"
    fi
    if [ -f "${VERIFY_MODPROBE_CONF}" ]; then
        printf 'Configured     : %s\n' "$(grep -E '^[[:space:]]*options[[:space:]]+iwlwifi[[:space:]]+force_mcc=' "${VERIFY_MODPROBE_CONF}" || echo '<commented / disabled>')"
    else
        printf 'Config file    : %s not found\n' "${VERIFY_MODPROBE_CONF}"
    fi

    print_section "Regulatory Domain"
    regdomain_line="$(iw reg get 2>/dev/null | grep -E '^phy#[0-9]+ \(self-managed\)|^country ' | tr '\n' '; ')"
    printf 'Summary        : %s\n' "${regdomain_line:-not available}"
    if iw reg get 2>/dev/null | grep -q "country ${VERIFY_EXPECTED_COUNTRY}"; then
        report_check "country ${VERIFY_EXPECTED_COUNTRY} present" "yes"; passed_checks=$((passed_checks + 1))
    else
        report_check "country ${VERIFY_EXPECTED_COUNTRY} present" "no"
    fi

    print_section "Summary"
    printf 'Passed checks  : %d (reference minimum: %d)\n' "${passed_checks}" "${VERIFY_MIN_CHECKS}"
    printf 'For full criteria see docs/TESTING.md\n'
    return 0
}

main
exit $?
