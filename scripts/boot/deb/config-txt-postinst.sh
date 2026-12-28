#!/bin/bash
# Direct placement
configtxt_place() {
    cp -r /tmp-boot/boot-configtxt/* /boot/

}
# Versions of walnutpi-1b after 20260520 added the screen option
# Patch for this upgrade
handle_screen_migration() {
    local dest="$1"
    local src="$2"
    
    # Check whether src contains the screen option
    local has_screen_in_src=false
    if grep -q "^screen=" "$src"; then
        has_screen_in_src=true
    fi
    
    # Check whether dest contains the screen option
    local has_screen_in_dest=false
    if grep -q "^screen=" "$dest"; then
        has_screen_in_dest=true
    fi
    
    # Migrate only when src has screen but dest does not
    if $has_screen_in_src && ! $has_screen_in_dest; then
        # Read the overlays option from dest
        local overlays_value=""
        while IFS= read -r line; do
            if [[ "$line" =~ ^overlays=(.*)$ ]]; then
                overlays_value="${BASH_REMATCH[1]}"
                break
            fi
        done < "$dest"
        
        # Determine the screen setting from the overlays value
        local new_screen_value=""
        if echo "$overlays_value" | grep -qw "tft35"; then
            new_screen_value="lcd35-st7796"
        elif echo "$overlays_value" | grep -qw "tft15"; then
            new_screen_value="lcd15-st7789"
        fi
        
        # If a matching screen type is found, update the screen option in src
        if [ -n "$new_screen_value" ]; then
            sed -i "s/^screen=.*/screen=${new_screen_value}/" "$src"
        fi
    fi
}

# Compare configurations
configtxt_compare() {
    dest="/boot/config.txt"
    src="/tmp-boot/boot-configtxt/config.txt"
    
    # Handle screen option migration for walnutpi-1b upgrades from versions before 20260520
    handle_screen_migration "$dest" "$src"
    
    # Create a temporary file to build the new configuration
    tmp_file=$(mktemp)
    
    # Read options from dest into an associative array
    declare -A old_config
    while IFS= read -r line; do
        # Skip blank lines and comment lines
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
        # Extract option name and value
        if [[ "$line" =~ ^([^=]+)=(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            value="${BASH_REMATCH[2]}"
            old_config["$key"]="$value"
        fi
    done < "$dest"
    
    # Iterate through the src file, skipping the first line as well
    first_line=true
    while IFS= read -r line; do
        # Skip the first line
        if $first_line; then
            first_line=false
            echo "$line" >> "$tmp_file"
            continue
        fi
        
        # Skip blank lines and comment lines; write others directly
        if [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]]; then
            echo "$line" >> "$tmp_file"
            continue
        fi
        
        # Extract the option name
        if [[ "$line" =~ ^([^=]+)=(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            # Check whether dest has the same option
            if [[ -n "${old_config[$key]+x}" ]]; then
                # Option exists: use the value from dest
                echo "${key}=${old_config[$key]}" >> "$tmp_file"
            else
                # Option does not exist: use the value from src
                echo "$line" >> "$tmp_file"
            fi
        else
            # Line is not in option format: write it directly
            echo "$line" >> "$tmp_file"
        fi
    done < "$src"
    
    # Write the new configuration back to dest
    cp "$tmp_file" "$dest"
    rm -f "$tmp_file"
}
case "$1" in
    configure)
        old_version="$2"
        new_version="$3"
        echo "Updating from version $old_version to version $new_version"
        if [ ! -f /boot/config.txt ]; then
            configtxt_place
        else
            configtxt_compare
        fi
        
        set-device

        BLOCK_DEVICE=$(findmnt "/" -o SOURCE -n)
        ROOTFS_PARTUUID=$(blkid -s PARTUUID -o value $BLOCK_DEVICE)
        if [ -z "$ROOTFS_PARTUUID" ]; then
            echo "Failed to determine the UUID"
            exit
        fi
        echo "rootdev=PARTUUID=${ROOTFS_PARTUUID}" | sudo tee -a /boot/config.txt


        ;;
    abort-upgrade|abort-remove|abort-deconfigure)
        ;;

esac
exit 0