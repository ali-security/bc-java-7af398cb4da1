#!/bin/bash
# Seal Travis test leg: provisions the JDKs bc-java's Gradle build expects
# (Gradle on JDK 21, BC_JDK8/11/17 toolchains as in ci/test.sh), fetches the
# bc-test-data release matching this tag, and runs one slice of the suite.
set -euo pipefail

LEG="${1:?usage: seal-travis-test.sh <leg>}"
JDK_ROOT="$HOME/seal-jdks"

fetch_jdk() {
    local name="$1" release="$2"
    mkdir -p "$JDK_ROOT/$name"
    curl -fsSL --retry 5 "https://api.adoptium.net/v3/binary/version/${release}/linux/x64/jdk/hotspot/normal/eclipse" \
        | tar -xz -C "$JDK_ROOT/$name" --strip-components=1
}

fetch_jdk 21 'jdk-21.0.5%2B11'
fetch_jdk 8 'jdk8u432-b06'
fetch_jdk 11 'jdk-11.0.25%2B9'
fetch_jdk 17 'jdk-17.0.13%2B11'

export JAVA_HOME="$JDK_ROOT/21"
export PATH="$JAVA_HOME/bin:$PATH"
export BC_JDK8="$JDK_ROOT/8"
export BC_JDK11="$JDK_ROOT/11"
export BC_JDK17="$JDK_ROOT/17"
java -version

# Test data: TestResourceFinder walks up from the working directory to find bc-test-data.
if [ ! -d ../bc-test-data ]; then
    curl -fsSL --retry 5 https://codeload.github.com/bcgit/bc-test-data/tar.gz/refs/tags/r1rv79 | tar -xz -C ..
    mv ../bc-test-data-r1rv79 ../bc-test-data
fi

case "$LEG" in
    core-other)
        TASKS=(:core:test '-PexcludeTests=org.bouncycastle.pqc.crypto.test.*') ;;
    core-pqc)
        TASKS=(:core:test --tests 'org.bouncycastle.pqc.crypto.test.*') ;;
    prov)
        TASKS=(:prov:test :prov:test8 -x :prov:test11 -x :prov:test15 -x :prov:test21) ;;
    prov-mrjar)
        TASKS=(:prov:test11 :prov:test15 :prov:test21 -x :prov:test -x :prov:test8) ;;
    util-pkix-pg)
        TASKS=(:util:test :pkix:test :pg:test) ;;
    *)
        echo "unknown leg: $LEG" >&2
        exit 2 ;;
esac

# Travis kills a job after 10 minutes without output; single test classes can run longer.
( while true; do sleep 300; echo "[seal keepalive] $(date -u +%H:%M:%S)"; done ) &
KEEPALIVE=$!

set +e
./gradlew --no-daemon --console=plain -s --init-script ci/seal-init.gradle "${TASKS[@]}"
RC=$?
set -e
kill "$KEEPALIVE"

echo "===== SEAL TEST SUMMARY (leg $LEG, gradle exit $RC) ====="
if [ -f build/seal-test-summary.txt ]; then
    cat build/seal-test-summary.txt
else
    echo "no test summary was written"
fi
exit "$RC"
