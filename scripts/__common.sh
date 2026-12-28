#!/bin/bash

# Get which user ran the script before sudo, then execute commands with that user's permissions
run_as_user() {
    local original_user=$(who am i | awk '{print $1}')
    if [ -z $original_user ]; then
        bash -c "$*"
    else
        sudo -u $original_user bash -c "$*"
    fi
}
exit_if_last_error() {
    if [[ $? -ne 0 ]]; then
        echo "The previous command failed, the script will exit."
        exit 1
    fi
}

run_as_silent() {
    $@ >/dev/null 2>&1
}

run_slient_when_successfuly() {
    local output
    output=$("$@" 2>&1)
    local exit_status=$?
    if [ $exit_status -ne 0 ]; then
        echo "$output"
    fi
}

create_dir() {
    local directory_path=$1
    if [ ! -d "$directory_path" ]; then
        mkdir -p "$directory_path"
    fi
}

# Need to define a LOG_FILE variable pointing to the log file
log_record() {
    # echo "$(date +%Y-%m-%d_%H:%M:%S) $*" >> $LOG_FILE
    echo -e "[$(date +%M:%S)]$@" >>$LOG_FILE
}

run_status() {
    local message=$1
    shift
    local max_retries=5
    local retry_delay=5
    local retries=0
    local start_time=$(date +%s)

    while [ $retries -lt $max_retries ]; do
        echo -e -n "...\t$message"
        local output
        output=$("$@" 2>&1)
        local exit_status=$?
        log_record $output
        if [ $exit_status -ne 0 ]; then
            echo -e "\r\033[31m[error]\033[0m"
            echo -e "$output"
            echo -e "Retrying in $retry_delay seconds..."
            sleep $retry_delay
            retry_delay=$((retry_delay + 5))
            ((retries++))
            log_record "[error]\t${message}"
        else
            local end_time=$(date +%s)
            local duration=$((end_time - start_time))
            echo -e "\r\033[32m[ok]\033[0m\t${message}\t${duration}s"
            log_record "[ok]\t${message}\t${duration}s"
            break
        fi
    done

    if [ $retries -eq $max_retries ]; then
        echo -e "\r\033[31m[error]\033[0m\t$message - Maximum retries reached."
        exit $exit_status
    fi
}

run_status_no_retry() {
    local message=$1
    shift
    local start_time=$(date +%s)

    echo -e -n "...\t$message"
    local output
    output=$("$@" 2>&1)
    local exit_status=$?
    if [ $exit_status -ne 0 ]; then
        echo -e "\r\033[31m[error]\033[0m"
        echo -e "$output"
    else
        local end_time=$(date +%s)
        local duration=$((end_time - start_time))
        echo -e "\r\033[32m[ok]\033[0m\t${message}\t${duration}s"
    fi

}

mount_chroot() {
    local target=$1
    mount -t proc chproc "${target}"/proc
    mount -t sysfs chsys "${target}"/sys
    mount -t devtmpfs chdev "${target}"/dev || mount --bind /dev "${target}"/dev
    mount -t devpts chpts "${target}"/dev/pts
}

umount_chroot() {
    local target=$1
    while grep -Eq "${target}.*(dev|proc|sys)" /proc/mounts; do
        umount -l --recursive "${target}"/dev >/dev/null 2>&1
        umount -l "${target}"/proc >/dev/null 2>&1
        umount -l "${target}"/sys >/dev/null 2>&1
        sleep 5
    done
}

# Unmount the specified mount point
unmount_point() {
    local mount_point=$1
    if mountpoint -q "$mount_point"; then
        echo "Unmounting $mount_point"
        while mountpoint -q "$mount_point"; do
            umount "$mount_point"
            sleep 1
        done
    fi
}

clone_url() {
    local git_url="$1"
    local dir_name=$(basename "$git_url" .git)

    if [ -d "$dir_name" ]; then
        cd "$dir_name"
        run_as_user git config --global --add safe.directory $(pwd)
        echo "pull : $git_url"
        run_as_user git pull
    else
        echo "clone : $git_url"
        run_as_user git clone $git_url
    fi
}
clone_branch() {
    local git_url="$1"
    local branch="$2"

    local dir_name=$(basename "$git_url" .git)
    [[ -n $3 ]] && dir_name=$3

    if [ -d "$dir_name" ]; then
        cd "$dir_name"
        run_as_user git config --global --add safe.directory $(pwd)
        echo "pull : $git_url"
        run_as_user git pull
    else
        echo "clone : $git_url"
        run_as_user git clone -b $branch --depth 1 $git_url $dir_name
    fi
}

cp_file_if_exsit() {
    local file_path_source=$1
    local file_path_desc=$2
    if [ -f $file_path_source ]; then
        cp $file_path_source $file_path_desc
    fi
}
replace_in_file() {
    local file_path=$1
    local search_string=$2
    local replace_string=$3

    if [ ! -f "$file_path" ]; then
        echo "File $file_path does not exist."
        return 1
    fi

    # Use sed to perform the replacement
    sed -i "s/$search_string/$replace_string/g" "$file_path"
    exit_if_last_error "Failed to replace string: $search_string -> $replace_string in file $file_path"
}

# Get the Linux version number, e.g. 5.15.147 6.1.9 6.6.36-g4c2753247479
# Prefer reading the build artifact include/config/kernel.release (consistent with actual make output),
# and fall back to parsing the Makefile if not built.
# Parameter description:
# $1 - src_dir: location of the Linux source project
get_linux_version() {
    local src_dir=$1

    if [[ ! -d "$src_dir" ]]; then
        echo "Directory does not exist: $src_dir"
        return 1
    fi

    # Prefer using the version number in the build artifact (including dynamic suffixes such as CONFIG_LOCALVERSION / CONFIG_LOCALVERSION_AUTO)
    local kernel_release_file="$src_dir/include/config/kernel.release"
    if [[ -f "$kernel_release_file" ]]; then
        cat "$kernel_release_file"
        return
    fi

    local makefile="$src_dir/Makefile"
    if [[ ! -f "$makefile" ]]; then
        echo "Cannot find Makefile in directory: $src_dir"
        return 1
    fi

    local version=$(grep -E '^VERSION = ' "$makefile" | cut -d ' ' -f 3)
    local patchlevel=$(grep -E '^PATCHLEVEL = ' "$makefile" | cut -d ' ' -f 3)
    local sublevel=$(grep -E '^SUBLEVEL = ' "$makefile" | cut -d ' ' -f 3)
    local extraversion=$(grep -E '^EXTRAVERSION = ' "$makefile" | cut -d ' ' -f 3)
    echo "$version.$patchlevel.$sublevel$extraversion"
}

# Safely remove temporary directory function, to prevent accidentally deleting key system directories
safe_remove_tmp_dir() {
    local dir_path=$1
    
    if [ -z "$dir_path" ] || [ "$dir_path" = "/" ]; then
        echo "Error: attempted to delete invalid path: $dir_path"
        return 1
    fi
    if [[ "$dir_path" != *"/tmp/"* && "$dir_path" != *".tmp/"* && "$dir_path" != *"/tmp."* ]]; then
        echo "Error: attempted to delete non-temporary directory: $dir_path"
        return 1
    fi
    if [ -d "$dir_path" ]; then
        echo "Deleting temporary directory: $dir_path"
        rm -r "$dir_path"
        return 0
    else
        echo "Directory does not exist, nothing to delete: $dir_path"
        return 0
    fi
}

