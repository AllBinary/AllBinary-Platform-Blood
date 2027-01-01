#!/usr/bin/env bash
# Blood check of the converted project, run by the exec plugin of its pom. BloodBuildCheck (Java, next to this file in
# planned_language_build/blood) joins the runtime, the dependency sources of the module's Maven class path (duplicates by
# java-classpath-order.txt) and the project into one Blood package, runs blood check and blood build --dev (MSVC lld-link)
# and runs every static initializer (jcheck.exe with a random key); see BloodBuildCheck.java. (Blood integration s1:
# replaces the perl join.)
# Usage (from the pom): build-cygwin.sh source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags"
#   artifactId fail_on_error --maven-classpath <classpath>
# Environment: BLOODCHECK_HOME (folder with BloodBuildCheck.java), BLOODCHECK_CLASSES (a compiled checker folder, used when
# given), BLOOD_VCVARS, and the BLOODCHECK_* settings of BloodBuildCheck.
HOME_DIR="${BLOODCHECK_HOME:-G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/planned_language_build/blood}"
if [ -n "${BLOODCHECK_CLASSES:-}" ]; then
    exec java -Xmx1g -cp "$BLOODCHECK_CLASSES" BloodBuildCheck "$@"
fi
exec java -Xmx1g "$HOME_DIR/BloodBuildCheck.java" "$@"
