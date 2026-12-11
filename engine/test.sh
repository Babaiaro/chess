#!/bin/sh
# Compiles the engine and runs its tests with nothing but a JDK (11+).
set -e
cd "$(dirname "$0")"
out=build/test-classes
rm -rf "$out" && mkdir -p "$out"
javac --release 11 -d "$out" $(find src/main/java src/test/java -name '*.java')
java -cp "$out" com.insidechess.engine.EngineTests
# Play through every lesson in the app's Learn section with the engine.
java -cp "$out" com.insidechess.engine.LessonCheck ../app/assets/lessons.json
