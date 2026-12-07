# Copyright 2024 Advanced Micro Devices, Inc.  All rights reserved.
#
#  Licensed under the Apache License, Version 2.0 (the "License");
#  you may not use this file except in compliance with the License.
#  You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
#  Unless required by applicable law or agreed to in writing, software
#  distributed under the License is distributed on an "AS IS" BASIS,
#  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#  See the License for the specific language governing permissions and
#  limitations under the License.
ARG GO_VERSION=1.27.3

# KUBE-38: the toolchain is integrity-checked on pull, since Docker verifies
# every layer against its digest in the image manifest.
FROM golang:${GO_VERSION} AS gotoolchain

FROM registry.access.redhat.com/ubi9/ubi:9.8 as builder
# The labeller reads GPU state from /sys and /dev/dri, both root-owned on the
# host. A non-root USER would leave the image unable to start.
#trivy:ignore:AVD-DS-0002
USER root
RUN dnf install -y 'dnf-command(config-manager)' && \
    dnf config-manager --add-repo=https://mirror.stream.centos.org/9-stream/BaseOS/x86_64/os/ && \
    dnf config-manager --add-repo=https://mirror.stream.centos.org/9-stream/AppStream/x86_64/os/ && \
    rpm --import https://www.centos.org/keys/RPM-GPG-KEY-CentOS-Official && \
    dnf install git pkgconfig gcc gcc-c++ make glibc-devel binutils libdrm-devel -y && \
    dnf clean all
COPY --from=gotoolchain /usr/local/go /usr/local/go
ENV PATH="/usr/local/go/bin:${PATH}"
ENV GOPATH="/go"
RUN mkdir -p /go/src/github.com/ROCm/k8s-device-plugin
ADD . /go/src/github.com/ROCm/k8s-device-plugin
WORKDIR /go/src/github.com/ROCm/k8s-device-plugin/cmd/k8s-node-labeller
RUN go install \
    -ldflags="-X main.gitDescribe=$(git -C /go/src/github.com/ROCm/k8s-device-plugin/ describe --always --long --dirty)"

FROM registry.access.redhat.com/ubi9/ubi-minimal:9.8
LABEL \
    name="amd-k8s-node-labeller" \ 
    maintainer="shrey.ajmera@amd.com,yan.sun3@amd.com,praveenkumar.shanmugam@amd.com,nitish.bhat@amd.com,sriram.ravishankar@amd.com,udaybhaskar.biluri@amd.com" \
    vendor="Advanced Micro Devices, Inc." \
    version="latest" \
    release="latest" \
    summary="The AMD Node Labeller automatically detects and labels Kubernetes nodes with AMD GPU hardware." \
    description="The AMD Node Labeller automatically detects and labels Kubernetes nodes with AMD GPU hardware. This tool automatically labels nodes with GPU properties if a node has one or more AMD GPU installed."
RUN mkdir -p /licenses && \
    microdnf upgrade -y && \
    microdnf install -y ca-certificates libdrm && \
    microdnf clean all
ADD ./LICENSE /licenses/LICENSE
# Installed outside /root, which is mode 0550, so the labeller can also run
# under a non-root UID. The link keeps manifests that run ./k8s-node-labeller
# from /root working.
COPY --from=builder /go/bin/k8s-node-labeller /usr/local/bin/k8s-node-labeller
RUN ln -s /usr/local/bin/k8s-node-labeller /root/k8s-node-labeller
COPY --from=builder /go/src/github.com/ROCm/k8s-device-plugin/cmd/k8s-node-labeller/amdgpu.ids /usr/share/libdrm/amdgpu.ids
CMD ["k8s-node-labeller"]