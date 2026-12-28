#!/bin/bash

DOCKER_IMAGE_NAME=walnutpi-build:1.2
CONTAINER_NAME="walnutpi-build-$(date +%s)"

echo_red() {
    echo -e -n "\r\033[31m$1\033[0m"
}
echo_green() {
    echo -e -n "\r\033[32m$1\033[0m"
}
echo_blue() {
    echo -e -n "\r\033[36m$1\033[0m"
}

echo_green "[Create image] \t"
if docker images --format "{{.Repository}}:{{.Tag}}" | grep -q "^${DOCKER_IMAGE_NAME}$"; then
    echo "'$DOCKER_IMAGE_NAME' already exists"
else
    echo "'$DOCKER_IMAGE_NAME' does not exist, starting build..."
    docker build -t $DOCKER_IMAGE_NAME .
fi

# Check whether arguments were passed
if [ $# -eq 0 ]; then
    # No arguments passed, enter interactive mode
    echo_green "[Enter container]\t"
    echo "Starting interactive container..."
    
    docker run --name "$CONTAINER_NAME" \
    --privileged \
    --network host \
    -v /etc/hosts:/etc/hosts:ro \
    -v /etc/resolv.conf:/etc/resolv.conf:ro \
    -v /etc/localtime:/etc/localtime:ro \
    -v "$(pwd):$(pwd)" \
    -w "$(pwd)" \
    -it --rm "$DOCKER_IMAGE_NAME" bash
else
    # Arguments passed, execute all arguments as a command
    RUN_COMMAND="$@"
    echo_green "[Run]\t"
    echo "$RUN_COMMAND"
    
    docker run --name "$CONTAINER_NAME" \
    --privileged \
    --network host \
    -v /etc/hosts:/etc/hosts:ro \
    -v /etc/resolv.conf:/etc/resolv.conf:ro \
    -v /etc/localtime:/etc/localtime:ro \
    -v "$(pwd):$(pwd)" \
    -w "$(pwd)" \
    -it --rm "$DOCKER_IMAGE_NAME" bash -c "$RUN_COMMAND"
fi