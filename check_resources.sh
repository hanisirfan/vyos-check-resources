#!/bin/vbash

# Sourcing the VyOS template to make the 'run' command available
source /opt/vyatta/etc/functions/script-template

echo "--- VRRP ID Status ---"

# Get used VRIDs from the operational command
# We use 'run' inside the script to call the VyOS CLI
vrrp_output=$(run show vrrp)
used_vrids=$(echo "$vrrp_output" | awk 'NR>2 {print $3}' | sort -n | uniq)

echo "Used VRIDs:"
if [ -z "$used_vrids" ]; then
    echo "None found."
else
    echo $used_vrids | tr ' ' ','
fi
echo ""

echo "Available VRIDs (First 20 shown):"
available_vrids=""
count=0
for i in {1..255}; do
    # check if i is in the list of used_vrids
    if ! echo "$used_vrids" | grep -qw "$i"; then
        available_vrids+="$i "
        ((count++))
    fi
    [[ $count -eq 20 ]] && break
done
echo "$available_vrids..."
echo "--------------------------------"

# --- IP Prefix Logic ---
ip2int() {
    local a b c d
    IFS=. read -r a b c d <<< "$1"
    echo "$(((a << 24) + (b << 16) + (c << 8) + d))"
}

int2ip() {
    local ui32=$1; shift
    local ip n
    for n in 1 2 3 4; do
        ip=$((ui32 & 0xff))${ip:+.}$ip
        ui32=$((ui32 >> 8))
    done
    echo "$ip"
}

echo ""
read -p "Enter VRRP Prefix Parent (e.g., 10.0.6.0/23): " parent_prefix
read -p "Enter desired prefix size (e.g., 31): " target_mask_size

# Basic validation
if [[ ! $parent_prefix =~ / ]]; then
    echo "Error: Please include the CIDR mask (e.g., /23)"
    exit 1
fi

parent_net=$(echo $parent_prefix | cut -d'/' -f1)
parent_mask=$(echo $parent_prefix | cut -d'/' -f2)

parent_int=$(ip2int $parent_net)
num_ips=$(( 2**(32 - parent_mask) ))
parent_end_int=$(( parent_int + num_ips - 1 ))

# Get all currently used IPs on the system
used_ips=$(run show interfaces | awk '{print $2}' | grep '/' | cut -d'/' -f1)

echo "Searching for available /$target_mask_size inside $parent_prefix..."
echo "--------------------------------"

step=$(( 2**(32 - target_mask_size) ))
found_count=0

for (( i=parent_int; i<=parent_end_int; i+=step )); do
    is_used=false

    for (( j=0; j<step; j++ )); do
        current_check_ip=$(int2ip $((i + j)))
        if echo "$used_ips" | grep -qw "$current_check_ip"; then
            is_used=true
            break
        fi
    done

    if [ "$is_used" = false ]; then
        echo "Available: $(int2ip $i)/$target_mask_size"
        ((found_count++))
    fi

    if [ $found_count -ge 15 ]; then
        echo "... only showing first 15 matches."
        break
    fi
done

if [ $found_count -eq 0 ]; then
    echo "No available /$target_mask_size prefixes found in $parent_prefix."
fi
