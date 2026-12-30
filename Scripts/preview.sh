#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build docs
swiftc -D DEBUG -parse-as-library Sources/LarkMac/{Agenda,LarkCLI,CalendarModel,Panel,FeishuTask,TaskListModel,TaskPanel}.swift Scripts/Preview.swift -o .build/preview
.build/preview
