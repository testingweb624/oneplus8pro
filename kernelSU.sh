```bash
#!/usr/bin/env bash
set -Eeuo pipefail

GREEN='\033[32m'
RED='\033[31m'
YELLOW='\033[33m'
NC='\033[0m'

VERSION="${VERSION:?VERSION environment variable is not set}"
KERNELSU_VERSION="${KERNELSU_VERSION:-stable-pin}"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}       KernelSU Setup${NC}"
echo -e "${GREEN}========================================${NC}"
echo "Kernel: $VERSION"
echo "KernelSU version: $KERNELSU_VERSION"

# Check dependencies
command -v python3 >/dev/null || {
    echo -e "${RED}Python3 is missing.${NC}"
    exit 1
}

command -v jq >/dev/null || {
    echo -e "${RED}jq is missing.${NC}"
    exit 1
}

# Check YAML file
[[ -f sources.yaml ]] || {
    echo -e "${RED}sources.yaml not found.${NC}"
    exit 1
}

# Convert YAML to JSON
json="$(python3 -c '
import sys, yaml, json
with open("sources.yaml", "r") as f:
    data = yaml.safe_load(f)
json.dump(data, sys.stdout)
')"

[[ -n "$json" ]] || {
    echo -e "${RED}Failed to parse sources.yaml.${NC}"
    exit 1
}

# Read commands from the current sources.yaml structure
commands="$(jq -er '
    .KernelSU.version["stable-pin"]
    | if type == "array" and length > 0 then .[]
      else error("KernelSU.version.stable-pin is missing or empty")
      end
' <<< "$json")" || {
    echo -e "${RED}Could not find KernelSU commands in sources.yaml.${NC}"
    exit 1
}

echo
echo -e "${YELLOW}Commands to execute:${NC}"
printf '%s\n' "$commands"

echo
echo -e "${GREEN}Executing KernelSU setup...${NC}"

# Execute each command in the current shell
while IFS= read -r command; do
    [[ -z "$command" ]] && continue

    command="${command//kernelsu-version/$KERNELSU_VERSION}"

    echo
    echo -e "${YELLOW}Running: $command${NC}"

    eval "$command"
done <<< "$commands"

echo
echo -e "${GREEN}KernelSU setup completed successfully.${NC}"
```
