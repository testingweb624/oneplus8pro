#!/bin/bash

# Get version from GitHub environment variable
version=${VERSION}

# Check if version is provided
if [ -z "$version" ]
then
    echo "No version specified. No kernel or clang will be cloned. Exiting..."
    exit 1
fi

# Convert the YAML file to JSON
json=$(python -c "import sys, yaml, json; json.dump(yaml.safe_load(sys.stdin), sys.stdout)" < sources.yaml)

# Parse the JSON file
mapfile -d '' -t kernel_commands < <(echo "$json" | jq -j --arg version "$version" '.[$version].kernel[]? | @base64, "\u0000"')
mapfile -d '' -t clang_commands < <(echo "$json" | jq -j --arg version "$version" '.[$version].clang[]? | @base64, "\u0000"')

# Print the commands that will be executed
echo -e "\033[31mClone.sh will execute following commands corresponding to ${version}:\033[0m"
for encoded_command in "${kernel_commands[@]}"; do
    command=$(echo "$encoded_command" | base64 -d)
    echo -e "\033[32m$command\033[0m"
done
for encoded_command in "${clang_commands[@]}"; do
    command=$(echo "$encoded_command" | base64 -d)
    echo -e "\033[32m$command\033[0m"
done

# Clone the kernel and append clone path to the command
#echo "$kernel_commands" | while read -r command; do
 #   eval "$command kernel"
#done

# Clone the clang and append clone path to the command
for encoded_command in "${clang_commands[@]}"; do
    command=$(echo "$encoded_command" | base64 -d)
    eval "$command"
    pwd
    #ls kernel/clang
    sudo apt-get install lld clang clang-tools
done
