#!/usr/bin/env bash
# PassShell - Offline Linux Password Manager
# DEPENDENCIES: gpg, xclip, xdotool, zenity, yad
umask 077
ulimit -c 0

VAULT_DIR="$HOME/.pass_vault"
VAULT_ENC="$VAULT_DIR/vault.db.gpg"

if [ -d "/dev/shm" ] && [ -w "/dev/shm" ]; then
    RUNTIME_DIR="/dev/shm/pass_vault_$$"
    mkdir -p "$RUNTIME_DIR"
    chmod 700 "$RUNTIME_DIR"
else
    echo "Security Error: RAM filesystem (/dev/shm) unavailable. Aborting to prevent disk exposure."
    exit 1
fi

VAULT_TXT="$RUNTIME_DIR/vault.db.tmp"

mkdir -p "$VAULT_DIR"
chmod 700 "$VAULT_DIR"

master_key=""

cleanup() {
    if [ -d "$RUNTIME_DIR" ]; then
        find "$RUNTIME_DIR" -type f -exec shred -u {} + 2>/dev/null || rm -rf "$RUNTIME_DIR"
        rm -rf "$RUNTIME_DIR"
    fi
}

safe_exit() {
    trap - EXIT INT TERM
    echo "Security: Purging volatile session cache elements..."
    cleanup
    unset master_key
    exit 0
}

trap safe_exit EXIT INT TERM


check_dependencies() {
    for cmd in gpg xclip xdotool zenity yad; do
        if ! command -v "$cmd" &>/dev/null; then
            echo " Error: Missing required dependency: $cmd"
            echo " Run: sudo apt update && sudo apt install gpg xclip xdotool zenity yad -y"
            exit 1
        fi
    done
}

generate_secure_password() {
    local len="${1:-14}"
    local pass=""
    while true; do
        pass=$(head -c 256 /dev/urandom | tr -dc 'A-Za-z0-9!@#$%' | head -c "$len")
        if [ ${#pass} -eq "$len" ] && \
           echo "$pass" | grep -q '[A-Z]' && \
           echo "$pass" | grep -q '[a-z]' && \
           echo "$pass" | grep -q '[0-9]' && \
           echo "$pass" | grep -q '[!@#$%]'; then
            echo "$pass"
            break
        fi
    done
}

unlock_vault() {
    if [ -f "$VAULT_ENC" ] && [ -s "$VAULT_ENC" ]; then
        master_key=$(zenity --password --title="PassShell: Security" \
            --text="Encrypted vault discovered.\nEnter Master Password to decrypt your database structure:" 2>/dev/null)
        
        if [ $? -ne 0 ] || [ -z "$master_key" ]; then
            zenity --warning --text="Access Denied: Unlock execution aborted." --timeout=3 2>/dev/null
            exit 1
        fi
        
        printf '%s\n' "$master_key" | gpg --batch --yes --passphrase-fd 0 --decrypt --output "$VAULT_TXT" "$VAULT_ENC" 2>/dev/null
        
        if [ $? -ne 0 ] || [ ! -f "$VAULT_TXT" ]; then
            zenity --error --text="Access Denied: Invalid Master Password or Decryption Failure." 2>/dev/null
            unset master_key
            exit 1
        fi
        chmod 600 "$VAULT_TXT"
    else
        master_key=$(zenity --password --title="PassShell: Initialize New Vault" \
            --text="Initializing fresh operational vault architecture.\nCreate a strong Master Password:" 2>/dev/null)
        [ -z "$master_key" ] && exit 1
        
        confirm_key=$(zenity --password --title="PassShell: Confirm Master Password" \
            --text="Confirm Master Password to seal vault:" 2>/dev/null)
        [ -z "$confirm_key" ] && exit 1
        
        if [ "$master_key" != "$confirm_key" ]; then
            zenity --error --text="Initialization Error: Passwords do not match!" 2>/dev/null
            exit 1
        fi
        
        touch "$VAULT_TXT"
        chmod 600 "$VAULT_TXT"
        echo "system_vault_anchor|admin|initialized" > "$VAULT_TXT"
        
        lock_vault
        zenity --info --text="Success: Vault securely initialized." --timeout=3 2>/dev/null
        sleep 1
    fi
}
lock_vault() {
    if [ -f "$VAULT_TXT" ]; then
        printf '%s\n' "$master_key" | gpg --batch --yes --passphrase-fd 0 --symmetric --cipher-algo AES256 --output "$VAULT_ENC" "$VAULT_TXT" 2>/dev/null
        if [ $? -eq 0 ] && [ -f "$VAULT_ENC" ]; then
            chmod 600 "$VAULT_ENC"
            return 0
        fi
    fi
    return 1
 }

add_credential_entry() {
    local entry_mode=$1
    local site="" username="" password="" gui_input=""
    
    gui_input=$(zenity --forms --title="PassShell: Create Entry" \
        --text="Configure your secure account :" \
        --separator=$'\x1f' \
        --add-entry="Website / App Name" \
        --add-entry="Username / Access ID" 2>/dev/null)
    
    if [ $? -ne 0 ] || [ -z "$gui_input" ]; then
        return
    fi
    
    site=$(echo "$gui_input" | cut -d$'\x1f' -f1 | xargs)
    username=$(echo "$gui_input" | cut -d$'\x1f' -f2 | xargs)
    
        if [ "$entry_mode" == "manual" ]; then
        local show_pass=0
        local form_out=""
        local field_type=":H"
        local toggle_label="Show Password:2"

        while true; do
            if [ "$show_pass" -eq 1 ]; then
                field_type=""
                toggle_label="Hide Password:2"
            else
                field_type=":H"
                toggle_label="Show Password:2"
            fi

            form_out=$(yad --form --title="PassShell: Manual Password" \
                --text="\n<b>Enter pre-existing manual password:</b>\n" \
                --separator=$'\x1f' \
                --width=400 --height=150 \
                --field="Password${field_type}" "$password" \
                --button="Cancel:1" \
                --button="$toggle_label" \
                --button="Save:0" 2>/dev/null)
            local btn_code=$?

            password=$(echo "$form_out" | cut -d$'\x1f' -f1)

            if [ $btn_code -eq 2 ]; then
                show_pass=$((1 - show_pass))
                continue
            elif [ $btn_code -ne 0 ] || [ -z "$password" ]; then
                return
            else
                break
            fi
        done
    else

        local pass_len=""
        pass_len=$(yad --scale --title="PassShell: Password Length" \
            --text="\n<b>Select desired password length (6 to 21 characters):</b>\n" \
            --value=14 --min-value=6 --max-value=21 --step=1 \
            --width=400 --height=150 \
            --button="Cancel":1 \
            --button="Generate":0 2>/dev/null)

        if [ $? -ne 0 ] || [ -z "$pass_len" ]; then
            return
        fi

        password=$(generate_secure_password "$pass_len")
    fi
    
    if [ -z "$site" ] || [ -z "$username" ]; then
        zenity --error --text="Validation Error: Site and Username fields are mandatory." 2>/dev/null
        return
    fi

    if [[ "$site" == *"|"* || "$username" == *"|"* || "$password" == *"|"* ]]; then
        zenity --error --text="Validation Error: The pipe character '|' is not allowed in any field." 2>/dev/null
        return
    fi
    
    if awk -F'|' -v s="${site,,}" -v u="${username,,}" 'tolower($1)==s && tolower($2)==u {found=1; exit} END {exit !found}' "$VAULT_TXT"; then
        zenity --warning --text="Identity Conflict: This account record already exists." 2>/dev/null
        return
    fi
    
    echo "$site|$username|$password" >> "$VAULT_TXT"
    lock_vault
    
    if [ "$entry_mode" == "generate" ]; then
        echo -n "$password" | xclip -selection clipboard 2>/dev/null
        zenity --info --text="Record stored securely!\nPassword bound to system clipboard buffer.\n\n[SECURITY]: Autowipe initialized for 20 seconds." --timeout=5 2>/dev/null
        (
            sleep 20
            echo -n "" | xclip -selection clipboard
        ) &
    else
        zenity --info --text="Record stored securely and encrypted to offline disk database!" --timeout=3 2>/dev/null
    fi
}

list_registered_identifiers() {
    local verification_key=""
    
    verification_key=$(zenity --password --title="PassShell: Security " \
        --text="Enter Master Password to authorize profile grid listing:" 2>/dev/null)
    
    if [ $? -ne 0 ] || [ "$verification_key" != "$master_key" ]; then
        zenity --error --text="Access Denied: Security signature mismatch. Action logged." 2>/dev/null
        unset verification_key
        return
    fi
    unset verification_key

    if [ ! -f "$VAULT_TXT" ]; then
         zenity --error --text="Error: Vault database cache missing or locked." 2>/dev/null
         return
    fi

    local search_query=""

    while true; do
        local yad_rows=()

        while IFS='|' read -r site user pass; do
            [ "$site" == "system_vault_anchor" ] && continue
            [ -z "$site" ] && continue

            if [ -n "$search_query" ]; then
                if [[ "${site,,}" != *"${search_query,,}"* ]] && [[ "${user,,}" != *"${search_query,,}"* ]]; then
                    continue
                fi
            fi

            yad_rows+=("$site" "$user")
        done < "$VAULT_TXT"

        local header_text="\n<b>Saved Accounts:</b>\n"
        local search_btn_label="Search:3"
        if [ -n "$search_query" ]; then
            header_text="\n<b>Showing matches for: \"$search_query\"</b>\n"
            search_btn_label="Clear Search:3"
        fi

        local selection=""
        selection=$(yad --list \
            --title="Active Registered Vault Identifiers" \
            --text="$header_text" \
            --width=520 --height=400 \
            --column="SITE/APP NAME" \
            --column="USERNAME/ID" \
            --print-column="0" \
            --separator="|" \
            --button="$search_btn_label" \
            --button="Delete Selected Account:2" \
            --button="Close:0" \
            "${yad_rows[@]}" 2>/dev/null)
        local exit_code=$?

        if [ $exit_code -eq 3 ]; then
            if [ -n "$search_query" ]; then
                search_query=""
            else
                search_query=$(zenity --entry --title="PassShell: Search Vault" \
                    --text="Enter Site/App or Username keyword to filter:" 2>/dev/null)
            fi
            continue

        elif [ $exit_code -eq 2 ]; then
            if [ -z "$selection" ]; then
                zenity --warning --text="Please click on an account row first before clicking Delete." --timeout=3 2>/dev/null
                continue
            fi

            local del_site del_user del_auth_key
            del_site=$(echo "$selection" | cut -d'|' -f1 | xargs)
            del_user=$(echo "$selection" | cut -d'|' -f2 | xargs)

            if zenity --question --title="PassShell: Confirm Deletion" \
                --text="Are you sure you want to permanently delete this account?\n\n<b>Site / App:</b> $del_site\n<b>Username:</b> $del_user" 2>/dev/null; then
                
                del_auth_key=$(zenity --password --title="PassShell: Authorize Deletion" \
                    --text="Enter Master Password to permanently delete:\n$del_site ($del_user)" 2>/dev/null)

                if [ $? -ne 0 ] || [ "$del_auth_key" != "$master_key" ]; then
                    zenity --error --text="Deletion Aborted: Invalid Master Password." 2>/dev/null
                    unset del_auth_key
                    continue
                fi
                unset del_auth_key

                : > "${VAULT_TXT}.new"
                chmod 600 "${VAULT_TXT}.new"

                while IFS='|' read -r s u p; do
                    if [ "$s" == "$del_site" ] && [ "$u" == "$del_user" ]; then
                        continue
                    fi
                    printf '%s|%s|%s\n' "$s" "$u" "$p" >> "${VAULT_TXT}.new"
                done < "$VAULT_TXT"

                if [ -s "${VAULT_TXT}.new" ]; then
                    cat "${VAULT_TXT}.new" > "$VAULT_TXT"
                    shred -u "${VAULT_TXT}.new" 2>/dev/null || rm -f "${VAULT_TXT}.new"
                    lock_vault
                    zenity --info --text="Deleted <b>$del_site ($del_user)</b> and updated encrypted database." --timeout=3 2>/dev/null
                else
                    rm -f "${VAULT_TXT}.new"
                    zenity --error --text="Deletion Error: Database modification aborted safely." 2>/dev/null
                fi
            fi
            continue
        else
            break
        fi
    done
}

execute_autofill() {
    local search_site="" search_user="" selected_line="" target_pass=""
    
    search_site=$(zenity --entry --title="PassShell Autofill: Site Search" \
        --text="Enter the Target Site / App name to query:" 2>/dev/null)
    [ -z "$search_site" ] && return
    
    search_user=$(zenity --entry --title="PassShell Autofill: Identity Search" \
        --text="Enter the specific Username / Access ID for this Site / App:" 2>/dev/null)
    [ -z "$search_user" ] && return

    selected_line=$(awk -F'|' -v s="${search_site,,}" -v u="${search_user,,}" 'tolower($1)==s && tolower($2)==u && $1!="system_vault_anchor" {print; exit}' "$VAULT_TXT")
    
    if [ -z "$selected_line" ]; then
        zenity --error --text="Query Failure: No exact match found for target identity." 2>/dev/null
        return
    fi
    
    target_pass=$(echo "$selected_line" | cut -d'|' -f3)
    local token_file="$VAULT_DIR/portal.token"

    if [ "$XDG_SESSION_TYPE" == "wayland" ] && [ ! -f "$token_file" ]; then
        zenity --info --title="PassShell: One-Time Wayland Setup" \
            --text="Ubuntu requires a one-time permission to allow direct typing.\n\nClick OK, then click <b>Share / Allow</b> on the system prompt.\n" \
            --width=420 2>/dev/null
    fi
    
    yad --form --title="" \
        --text="\n<big><b>[ACTION MATRIX REQUIRED]</b></big>\n\nQuick! Click inside your target password entry box now.\n\n<b>Typing payload stream automatically in 5 seconds...</b>\n" \
        --width=450 --height=160 \
        --timeout=5 \
        --timeout-indicator=top \
        --no-buttons 2>/dev/null

    if [ "$XDG_SESSION_TYPE" == "wayland" ] && command -v python3 &>/dev/null; then
        printf '%s' "$target_pass" | TOKEN_PATH="$token_file" python3 -c '
import os, sys, time
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gdk
import dbus
from dbus.mainloop.glib import DBusGMainLoop

DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
portal = bus.get_object("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop")
rd = dbus.Interface(portal, "org.freedesktop.portal.RemoteDesktop")

loop = GLib.MainLoop()
sender = bus.get_unique_name().replace(".", "_").lstrip(":")
token_path = os.environ["TOKEN_PATH"]
payload = sys.stdin.read()
saved_token = open(token_path).read().strip() if os.path.exists(token_path) else ""

def wait_response(req_path, callback):
    bus.add_signal_receiver(
        callback,
        dbus_interface="org.freedesktop.portal.Request",
        signal_name="Response",
        path=req_path
    )

def on_start(code, results):
    global payload
    if code != 0:
        loop.quit()
        sys.exit(1)
    if "restore_token" in results:
        with open(token_path, "w") as f:
            f.write(str(results["restore_token"]))
        os.chmod(token_path, 0o600)
    time.sleep(0.1)
    for ch in payload:
        keysym = Gdk.unicode_to_keyval(ord(ch))
        rd.NotifyKeyboardKeysym(session_handle, {}, keysym, 1)
        time.sleep(0.01)
        rd.NotifyKeyboardKeysym(session_handle, {}, keysym, 0)
        time.sleep(0.01)
    del payload
    loop.quit()

def on_select(code, results):
    if code != 0:
        loop.quit()
        sys.exit(1)
    tok = f"u{int(time.time()*1000)}"
    req = f"/org/freedesktop/portal/desktop/request/{sender}/{tok}"
    wait_response(req, on_start)
    rd.Start(session_handle, "", {"handle_token": tok})

def on_create(code, results):
    global session_handle
    if code != 0:
        loop.quit()
        sys.exit(1)
    session_handle = results["session_handle"]
    tok = f"u{int(time.time()*1000)}"
    req = f"/org/freedesktop/portal/desktop/request/{sender}/{tok}"
    wait_response(req, on_select)
    opts = {"handle_token": tok, "types": dbus.UInt32(1), "persist_mode": dbus.UInt32(2)}
    if saved_token:
        opts["restore_token"] = saved_token
    rd.SelectDevices(session_handle, opts)

tok = f"u{int(time.time()*1000)}"
req = f"/org/freedesktop/portal/desktop/request/{sender}/{tok}"
wait_response(req, on_create)
rd.CreateSession({"handle_token": tok, "session_handle_token": f"s{int(time.time()*1000)}"})
loop.run()
'
        if [ $? -ne 0 ]; then
            xdotool type --delay 20 -- "$target_pass"
        fi
    else
        xdotool type --delay 20 -- "$target_pass"
    fi
    
    unset target_pass
    unset selected_line
}

execute_migration_handshake() {
    local mig_choice="" raw_payload="" payload_string=""
    
    mig_choice=$(yad --title="PassShell: Migration Engine" \
        --text="\n<big><b>Select a migration mode:</b></big>\n" \
        --text-align=center \
        --width=400 --height=220 \
        --list \
        --column="Options":TEXT \
        --column="ID":HD \
        --no-headers \
        --print-column=2 \
        --button="Cancel":1 \
        --button="OK":0 \
        "<span font='14'>1. Export Database String</span>" "1" \
        "<span font='14'>2. Import Database String (Overwrite)</span>" "2" \
        "<span font='14'>3. Merge Database String (Add New)</span>" "3" 2>/dev/null)
        
    if [ $? -ne 0 ] || [ -z "$mig_choice" ]; then
        return
    fi
    
    mig_choice=$(echo "$mig_choice" | tr -d '|')
    
    if [ "$mig_choice" -eq 1 ]; then
        if [ -f "$VAULT_ENC" ]; then
            payload_string=$(base64 -w 0 "$VAULT_ENC")
            echo "$payload_string" > "$RUNTIME_DIR/export.tmp"
            
            while true; do
                yad --text-info --title="PassShell: Cryptographic Payload" \
                    --text="\n<b>COPY THE TEXT STREAM BELOW AND SAVE IT SECURELY:</b>\n" \
                    --width=480 --height=320 \
                    --no-wrap \
                    --filename="$RUNTIME_DIR/export.tmp" \
                    --button="Copy":10 \
                    --button="Close":0 2>/dev/null
                    
                export_action=$?
                
                if [ "$export_action" -eq 10 ]; then
                    if command -v xclip &>/dev/null; then
                        echo -n "$payload_string" | xclip -selection clipboard
                    elif command -v xsel &>/dev/null; then
                        echo -n "$payload_string" | xsel --clipboard --input
                    fi
                    continue
                else
                    break
                fi
            done
                
            shred -u "$RUNTIME_DIR/export.tmp" 2>/dev/null || rm -f "$RUNTIME_DIR/export.tmp"
        else
            yad --form --title="" --text="\n<b>Error: Encrypted vault database file not found on disk.</b>\n" --width=350 --height=120 --button="OK":0 2>/dev/null
        fi
        
    elif [ "$mig_choice" -eq 2 ] || [ "$mig_choice" -eq 3 ]; then
        raw_payload=$(yad --form --title="PassShell: Import Payload" \
            --text="\n<b>Paste your raw Base64 migration text stream below:</b>\n" \
            --width=480 --height=280 \
            --field="":MML "" \
            --button="Cancel":1 \
            --button="Import":0 2>/dev/null)
            
        if [ $? -ne 0 ] || [ -z "$raw_payload" ]; then
            yad --form --title="" --text="\n<b>Process Aborted: Empty data stream verified.</b>\n" --timeout=3 --width=350 --height=120 --button="Close":0 2>/dev/null
            return
        fi
        
        raw_payload=$(echo "$raw_payload" | tr -d '|' | tr -d '\n' | tr -d '\r' | xargs)
        
        local import_stage="$RUNTIME_DIR/import.gpg.tmp"
        local import_txt_stage="$RUNTIME_DIR/import.db.tmp"
        local import_key=""

        if echo -n "$raw_payload" | base64 -d > "$import_stage" 2>/dev/null && [ -s "$import_stage" ]; then
            yad --form --title="" \
                --text="\n<b>Payload verified! Extracting structured profiles...</b>\n\nNext: Enter the <b>original Master Password</b> of the database you are importing.\n" \
                --timeout=4 --width=420 --height=140 \
                --button="Continue":0 2>/dev/null

            import_key=$(zenity --password --title="PassShell: Security" \
                --text="Enter the original Master Password of the database you are importing:" 2>/dev/null)

            if [ -n "$import_key" ] && printf '%s\n' "$import_key" | gpg --batch --yes --passphrase-fd 0 --decrypt --output "$import_txt_stage" "$import_stage" 2>/dev/null && [ -s "$import_txt_stage" ]; then
                rm -f "$import_stage"

                if [ "$mig_choice" -eq 2 ]; then
                    mv -f "$import_txt_stage" "$VAULT_TXT"
                    chmod 600 "$VAULT_TXT"
                    lock_vault
                    unset import_key

                    yad --form --title="" \
                        --text="\n<b>Vault overwritten and re-encrypted successfully!</b>\n" \
                        --timeout=3 --width=400 --height=120 \
                        --button="Close":0 2>/dev/null
                else
                    local added_count=0 skipped_count=0
                    while IFS='|' read -r m_site m_user m_pass; do
                        [ -z "$m_site" ] || [ "$m_site" == "system_vault_anchor" ] && continue
                        if awk -F'|' -v s="${m_site,,}" -v u="${m_user,,}" 'tolower($1)==s && tolower($2)==u {found=1; exit} END {exit !found}' "$VAULT_TXT"; then
                            ((skipped_count++))
                        else
                            printf '%s|%s|%s\n' "$m_site" "$m_user" "$m_pass" >> "$VAULT_TXT"
                            ((added_count++))
                        fi
                    done < "$import_txt_stage"

                    shred -u "$import_txt_stage" 2>/dev/null || rm -f "$import_txt_stage"
                    lock_vault
                    unset import_key

                    yad --form --title="" \
                        --text="\n<b>Merge Complete!</b>\n\nNew accounts added: <b>$added_count</b>\nExisting/conflicting accounts skipped: <b>$skipped_count</b>\n" \
                        --width=400 --height=150 \
                        --button="OK":0 2>/dev/null
                fi
            else
                shred -u "$import_txt_stage" 2>/dev/null; rm -f "$import_stage" "$import_txt_stage"
                unset import_key
                yad --form --title="" \
                    --text="\n<b>Import Aborted: Invalid Master Password or corrupted GPG payload.</b>\n" \
                    --width=430 --height=130 \
                    --button="OK":0 2>/dev/null
            fi
        else
            rm -f "$import_stage"
            yad --form --title="" \
                --text="\n<b>Extraction Failure: Invalid or corrupted cryptographic payload.</b>\n" \
                --width=400 --height=120 \
                --button="OK":0 2>/dev/null
        fi
    fi
}

install_desktop_entry() {
    local app_dir="$HOME/.local/share/applications"
    local app_file="$app_dir/passshell.desktop"
    local desk_file="$HOME/Desktop/passshell.desktop"
    local script_path
    script_path=$(realpath "$0")

    if [ ! -f "$app_file" ] || ! grep -Fq "Exec=\"$script_path\"" "$app_file"; then
        mkdir -p "$app_dir"
        cat << EOF > "$app_file"
[Desktop Entry]
Version=1.0
Type=Application
Name=PassShell Vault
Comment=Offline Encrypted Password Manager
Exec="$script_path"
Icon=dialog-password
Terminal=false
Categories=Utility;Security;
StartupNotify=false
EOF
        chmod +x "$app_file"
        update-desktop-database "$app_dir" 2>/dev/null

        if [ -d "$HOME/Desktop" ]; then
            cp -f "$app_file" "$desk_file"
            chmod +x "$desk_file"
            gio set "$desk_file" metadata::trusted true 2>/dev/null
        fi
    fi
}



main() {
    check_dependencies
    install_desktop_entry
    unlock_vault
    
    while true; do
        module_id=$(yad --title="PassShell Hub" \
            --text="\n<big><b>Select an option:</b></big>\n" \
            --text-align=center \
            --width=350 --height=310 \
            --list \
            --column="Options":TEXT \
            --column="ID":HD \
            --no-headers \
            --print-column=2 \
            --button="Cancel":1 \
            --button="OK":0 \
            "<span font='15'>1. Generate New Password</span>" "1" \
            "<span font='15'>2. Record Existing Passwords</span>" "2" \
            "<span font='15'>3. Automated Targeted Autofill</span>" "3" \
            "<span font='15'>4. View Accounts List</span>" "4" \
            "<span font='15'>5. Backup and Migration</span>" "5" \
            "<span font='15'>6. Save and Close</span>" "6" 2>/dev/null)
            
        terminal_choice=$?
        
        if [ "$terminal_choice" -eq 1 ] || [ "$terminal_choice" -eq 252 ]; then
            safe_exit
        fi
        
        module_id=$(echo "$module_id" | tr -d '|')
        
        if [ -z "$module_id" ]; then
            continue
        fi

        case "$module_id" in
            1) add_credential_entry "generate" ;;
            2) add_credential_entry "manual" ;;
            3) execute_autofill ;;
            4) list_registered_identifiers ;;
            5) execute_migration_handshake ;;
            6) safe_exit ;; 
            *) safe_exit ;;
        esac
    done
}


main "$@"


