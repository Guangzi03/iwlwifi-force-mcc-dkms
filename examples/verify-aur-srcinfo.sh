#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only OR BSD-3-Clause
##
# @file verify-aur-srcinfo.sh
# @brief Read-only consistency checker for the AUR packaging directory.
#
# The Arch User Repository (AUR) treats .SRCINFO as the authoritative metadata
# source for the web page, dependency resolution and version display. Whenever
# PKGBUILD metadata (pkgver, pkgrel, source, sha256sums, conflicts, depends)
# changes without regenerating .SRCINFO via `makepkg --printsrcinfo`, AUR shows
# stale information and users may hit confusing checksum or dependency errors.
#
# This helper verifies that .SRCINFO matches PKGBUILD, that the immutable
# release tag is decoupled from pkgver/pkgrel, and that source/checksum entries
# align. Optionally it can check remote source availability (off by default).
# @note No root privileges required; never modifies any file.
##

# @brief Minimum number of source entries expected in .SRCINFO.
readonly AUR_VERIFY_MIN_SOURCE_COUNT=4
# @brief Default AUR subdirectory relative to the repository root.
readonly AUR_VERIFY_DEFAULT_DIR="Subpro/AUR"
# @brief Legacy tag expression that must not appear in AUR source URLs.
readonly AUR_VERIFY_LEGACY_TAG_EXPR='v\$\{pkgver\}-\$\{pkgrel\}'

# @brief Print a section header.
#  @param[in] section_title Human-readable title of the section.
print_section() {
    local section_title="$1"
    printf '\n=== %s ===\n' "${section_title}"
}

# @brief Report the outcome of a single check.
#  @param[in] check_label Short label of the check.
#  @param[in] check_ok    "yes" when passed, otherwise "no".
#  @param[in] check_hint  Optional remediation hint when failed.
report_check() {
    local check_label="$1"
    local check_ok="$2"
    local check_hint="${3:-}"
    if [ "${check_ok}" = "yes" ]; then
        printf '[OK]   %s\n' "${check_label}"
    else
        printf '[FAIL] %s\n' "${check_label}"
        [ -n "${check_hint}" ] && printf '       Hint: %s\n' "${check_hint}"
    fi
}

# @brief Resolve the repository root and the AUR directory to inspect.
#  @param[in] requested_dir Optional AUR directory supplied by the caller.
#  @return Absolute path to the AUR directory on stdout.
resolve_aur_directory() {
    local requested_dir="${1:-}"
    local script_dir
    local repo_root
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    repo_root="$(cd "${script_dir}/.." && pwd)"
    if [ -n "${requested_dir}" ]; then
        (cd "${requested_dir}" && pwd)
    else
        printf '%s\n' "${repo_root}/${AUR_VERIFY_DEFAULT_DIR}"
    fi
}

# @brief Check that required AUR files exist and are non-empty.
#  @param[in] aur_dir Absolute path to the AUR directory.
#  @return 0 when all required files exist, 1 otherwise.
check_required_files() {
    local aur_dir="$1"
    local required_file
    local all_present=0
    for required_file in PKGBUILD .SRCINFO LICENSE; do
        if [ -s "${aur_dir}/${required_file}" ]; then
            report_check "${required_file} present" "yes"
        else
            report_check "${required_file} present" "no" "missing or empty file in ${aur_dir}"
            all_present=1
        fi
    done
    return "${all_present}"
}

# @brief Verify .SRCINFO equals the fresh output of makepkg --printsrcinfo.
#  @param[in] aur_dir Absolute path to the AUR directory.
#  @return 0 when identical, 1 otherwise.
check_srcinfo_consistency() {
    local aur_dir="$1"
    local generated_srcinfo
    generated_srcinfo="$(cd "${aur_dir}" && makepkg --printsrcinfo 2>/dev/null)"
    if [ -z "${generated_srcinfo}" ]; then
        report_check ".SRCINFO generation" "no" "makepkg --printsrcinfo returned nothing"
        return 1
    fi
    if diff -u "${aur_dir}/.SRCINFO" <(printf '%s\n' "${generated_srcinfo}") >/dev/null 2>&1; then
        report_check ".SRCINFO matches PKGBUILD" "yes"
        return 0
    fi
    report_check ".SRCINFO matches PKGBUILD" "no" "run: makepkg --printsrcinfo > .SRCINFO"
    diff -u "${aur_dir}/.SRCINFO" <(printf '%s\n' "${generated_srcinfo}") || true
    return 1
}

# @brief Ensure the source URLs use an immutable tag instead of pkgver/pkgrel.
#  @param[in] aur_dir Absolute path to the AUR directory.
#  @return 0 when decoupled, 1 when the legacy coupled expression is found.
check_tag_decoupling() {
    local aur_dir="$1"
    if grep -Eq "${AUR_VERIFY_LEGACY_TAG_EXPR}" "${aur_dir}/PKGBUILD"; then
        report_check "source tag decoupled from pkgver/pkgrel" "no" \
            "introduce a fixed _tag='vX.Y.Z-N' and reference \${_tag} in source URLs"
        return 1
    fi
    report_check "source tag decoupled from pkgver/pkgrel" "yes"
    return 0
}

# @brief Verify source and sha256sums entry counts in .SRCINFO are aligned.
#  @param[in] aur_dir Absolute path to the AUR directory.
#  @return 0 when aligned, 1 otherwise.
check_source_checksum_alignment() {
    local aur_dir="$1"
    local source_count
    local checksum_count
    if [ ! -f "${aur_dir}/.SRCINFO" ]; then
        report_check "source/sha256sums aligned" "no" ".SRCINFO not found"
        return 1
    fi
    source_count="$(grep -c '^[[:space:]]*source = ' "${aur_dir}/.SRCINFO")"
    checksum_count="$(grep -c '^[[:space:]]*sha256sums = ' "${aur_dir}/.SRCINFO")"
    printf 'source entries    : %d\n' "${source_count}"
    printf 'sha256sum entries  : %d\n' "${checksum_count}"
    if [ "${source_count}" -ge "${AUR_VERIFY_MIN_SOURCE_COUNT}" ] \
       && [ "${source_count}" -eq "${checksum_count}" ]; then
        report_check "source/sha256sums aligned" "yes"
        return 0
    fi
    report_check "source/sha256sums aligned" "no" \
        "expected >= ${AUR_VERIFY_MIN_SOURCE_COUNT} matching source and sha256sums lines"
    return 1
}

# @brief Optional online check of every source URL and its sha256sum.
#  @param[in] aur_dir Absolute path to the AUR directory.
#  @return 0 when all sources match, 1 otherwise.
check_online_sources() {
    local aur_dir="$1"
    local -a source_urls=()
    local -a expected_checksums=()
    local entry_index
    local source_url
    local expected_sum
    local actual_sum
    local downloaded_file
    local failed=0

    mapfile -t source_urls < <(grep '^[[:space:]]*source = ' "${aur_dir}/.SRCINFO" | sed 's/^[[:space:]]*source = //')
    mapfile -t expected_checksums < <(grep '^[[:space:]]*sha256sums = ' "${aur_dir}/.SRCINFO" | sed 's/^[[:space:]]*sha256sums = //')

    for ((entry_index = 0; entry_index < ${#source_urls[@]}; entry_index++)); do
        source_url="${source_urls[${entry_index}]}"
        expected_sum="${expected_checksums[${entry_index}]:-}"
        downloaded_file="$(mktemp)"
        if curl -fsSL --max-time 20 "${source_url}" -o "${downloaded_file}" 2>/dev/null; then
            actual_sum="$(sha256sum "${downloaded_file}" | cut -d' ' -f1)"
            if [ "${actual_sum}" = "${expected_sum}" ]; then
                report_check "online $(basename "${source_url}")" "yes"
            else
                report_check "online $(basename "${source_url}")" "no" "sha256 mismatch"
                failed=1
            fi
        else
            report_check "online $(basename "${source_url}")" "no" "download failed"
            failed=1
        fi
        rm -f "${downloaded_file}"
    done
    return "${failed}"
}

# @brief Main verification routine.
#  @param[in] args Optional AUR directory and/or --online flag.
#  @return 0 when all checks pass, 1 otherwise.
main() {
    local aur_dir
    local online_mode="no"
    local argument
    local failed_checks=0

    for argument in "$@"; do
        case "${argument}" in
            --online) online_mode="yes" ;;
            *)        aur_dir="$(resolve_aur_directory "${argument}")" ;;
        esac
    done
    aur_dir="$(resolve_aur_directory "${aur_dir}")"

    print_section "AUR Package Consistency"
    printf 'AUR directory : %s\n' "${aur_dir}"
    printf 'Online checks : %s\n' "${online_mode}"

    print_section "Required Files"
    check_required_files "${aur_dir}" || failed_checks=$((failed_checks + 1))

    print_section "SRCINFO vs PKGBUILD"
    check_srcinfo_consistency "${aur_dir}" || failed_checks=$((failed_checks + 1))

    print_section "Tag Decoupling"
    check_tag_decoupling "${aur_dir}" || failed_checks=$((failed_checks + 1))

    print_section "Source / Checksum Alignment"
    check_source_checksum_alignment "${aur_dir}" || failed_checks=$((failed_checks + 1))

    if [ "${online_mode}" = "yes" ]; then
        print_section "Online Source Verification"
        check_online_sources "${aur_dir}" || failed_checks=$((failed_checks + 1))
    fi

    print_section "Summary"
    printf 'Failed check groups : %d\n' "${failed_checks}"
    if [ "${failed_checks}" -eq 0 ]; then
        printf 'Result              : PASS\n'
        return 0
    fi
    printf 'Result              : FAIL\n'
    printf 'See docs/AUR_MAINTENANCE.md for remediation steps.\n'
    return 1
}

main "$@"
exit $?
