#!/bin/zsh --no-rcs

####################################################################################################
#
# AD or PSSO Health EA
#
####################################################################################################
#
# Description
#
#   Checks for AD health status or PSSO registration, username, login type, and token status.
#
####################################################################################################
#
# HISTORY
#
#   Version 1.0.0, 12.17.2026, Mike Fredette (@beatlemike)
#
####################################################################################################

####################################################################################################
#
# Do The Thing
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logged-in User
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Get the logged-in user, blank if at the login window
logged_in_user=$(/usr/bin/stat -f %Su /dev/console)
[[ "$logged_in_user" == "root" ]] && logged_in_user=""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# AD Health
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# AD bind info
ad_info=$(/usr/sbin/dsconfigad -show 2>/dev/null)
ad_domain=$(echo "$ad_info" | /usr/bin/awk -F'= ' '/Active Directory Domain/ {print $2}')

# AD bound gets the AD health check
if [[ -n "$ad_domain" ]]; then

    ad_account=$(echo "$ad_info" | /usr/bin/awk -F'= ' '/Computer Account/ {print $2}')
    ad_realm=$(echo "$ad_domain" | /usr/bin/tr '[:lower:]' '[:upper:]')
    krb_cache="/tmp/ad_psso_ea_krb5cc"

    # Check if domain resolves
    if [[ -z $(/usr/bin/dscacheutil -q host -a name "$ad_domain" 2>/dev/null) ]]; then
        result="Bound / Offline (DNS)"

    # Check if DC reachable on LDAP port
    elif ! /usr/bin/nc -z -G 5 "$ad_domain" 389 >/dev/null 2>&1; then
        result="Bound / Offline (LDAP)"

    # Healthy if membership or Kerberos check passes
    elif /usr/bin/dsmemberutil checkmembership -U "$ad_account" -G "Domain Computers" 2>/dev/null | /usr/bin/grep -q "is a member" ||
         /usr/bin/kinit -k -c "$krb_cache" "${ad_account}@${ad_realm}" >/dev/null 2>&1; then
        result="Healthy"

    else
        result="Bound / Trust Broken"
    fi

    # Clean up the Kerberos ticket
    /bin/rm -f "$krb_cache"
fi

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# PSSO Status
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Not AD bound gets the PSSO check
if [[ -z "$ad_domain" ]]; then

    cache_dir="/Library/Application Support/Jamf/ORG/PSSOStatus"
    cache_file="${cache_dir}/psso_status.cache"

    # Grab app-sso output once, as the logged-in user
    if [[ -n "$logged_in_user" ]]; then
        psso_output=$(/bin/launchctl asuser "$(/usr/bin/id -u "$logged_in_user")" /usr/bin/sudo -u "$logged_in_user" /usr/bin/app-sso platform -s 2>/dev/null)
    else
        psso_output=$(/usr/bin/app-sso platform -s 2>/dev/null)
    fi

    # Not registered, nothing else to report
    if ! echo "$psso_output" | /usr/bin/grep -q '"registrationCompleted"[[:space:]]*:[[:space:]]*true'; then
        result="Not Bound / PSSO Not Registered"

    # No one logged in and no cache
    elif [[ -z "$logged_in_user" && ! -f "$cache_file" ]]; then
        result="PSSO Registered"

    else

        # Get user details and update the cache
        if [[ -n "$logged_in_user" ]]; then

            # Registered username from the local account record
            psso_user=$(/usr/bin/dscl . read "/Users/$logged_in_user" dsAttrTypeStandard:AltSecurityIdentities 2>/dev/null | /usr/bin/awk -F'SSO:' '/PlatformSSO/ {print $2}')

            # Login type
            case $(echo "$psso_output" | /usr/bin/grep '"loginType"' | /usr/bin/head -n1) in
                *SecureEnclave* ) login_type="Secure Enclave" ;;
                *Password* )      login_type="Password Sync" ;;
                * )               login_type="" ;;
            esac

            # Token received and expiration dates (UTC)
            token_received=$(echo "$psso_output" | /usr/bin/grep -A1 "Received:" | /usr/bin/tail -n1 | /usr/bin/awk '{print $1}')
            token_expires=$(echo "$psso_output" | /usr/bin/grep -A1 "Expiration:" | /usr/bin/tail -n1 | /usr/bin/awk '{print $1}')

            # Only cache PSSO users, root owned and readable by all
            if [[ -n "$psso_user" ]]; then
                /bin/mkdir -p "$cache_dir"
                {
                    echo "username=${psso_user}"
                    echo "login_type=${login_type}"
                    echo "token_received=${token_received}"
                    echo "token_expires=${token_expires}"
                    echo "cached=$(/bin/date +"%Y-%m-%d %H:%M:%S")"
                } > "$cache_file"
                /usr/sbin/chown root:wheel "$cache_dir" "$cache_file"
                /bin/chmod 755 "$cache_dir"
                /bin/chmod 644 "$cache_file"
            fi

        # Use the cache if no one logged in
        else
            psso_user=$(/usr/bin/awk -F'=' '/^username=/ {print $2}' "$cache_file")
            login_type=$(/usr/bin/awk -F'=' '/^login_type=/ {print $2}' "$cache_file")
            token_received=$(/usr/bin/awk -F'=' '/^token_received=/ {print $2}' "$cache_file")
            token_expires=$(/usr/bin/awk -F'=' '/^token_expires=/ {print $2}' "$cache_file")
            cached_on=$(/usr/bin/awk -F'=' '/^cached=/ {print $2}' "$cache_file")
        fi

        # Convert UTC to epoch
        received_epoch=$(/bin/date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$token_received" +"%s" 2>/dev/null)
        exp_epoch=$(/bin/date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$token_expires" +"%s" 2>/dev/null)

        # Check if token is expired
        expired="no"
        if [[ -n "$exp_epoch" ]] && (( $(/bin/date +"%s") > exp_epoch )); then
            expired="yes"
        fi

        # Token status: No Tokens, Expired, or Refreshed
        if [[ -z "$token_received" ]]; then
            token_status="No Tokens"
        elif [[ "$expired" == "yes" ]]; then
            token_status="Expired $(/bin/date -r "$exp_epoch" +"%Y-%m-%d %H:%M:%S")"
        elif [[ -n "$received_epoch" ]]; then
            token_status="Refreshed $(/bin/date -r "$received_epoch" +"%Y-%m-%d %H:%M:%S")"
        else
            token_status="Refreshed ${token_received}"
        fi

        # First line stays the same as before for smart groups, detail lines below
        result=$(
            if [[ "$expired" == "yes" ]]; then
                echo "PSSO Registered / Token Expired"
            else
                echo "PSSO Registered"
            fi
            [[ -n "$psso_user" ]] && echo "Username: ${psso_user}"
            echo "Login Type: ${login_type}"
            echo "Token Status: ${token_status}"
            [[ -n "$cached_on" ]] && echo "Cached: ${cached_on}"
        )
    fi
fi

####################################################################################################
#
# Exit
#
####################################################################################################

echo "<result>${result}</result>"
