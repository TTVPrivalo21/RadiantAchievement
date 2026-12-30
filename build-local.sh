#!/usr/bin/env bash
# Builds RadiantAchievements: Maven when available, otherwise javac against ~/.m2 + jar into target/.
# The version is read from pom.xml (plugin.yml receives it through ${project.version}).
# Override with: VERSION=x.y.z ./build-local.sh
set -euo pipefail
cd "$(dirname "$0")"

NAME="RadiantAchievements"
VERSION="${VERSION:-$(awk '/<artifactId>/ {seen=1} seen && /<version>/ {gsub(/.*<version>|<\/version>.*/, ""); print; exit}' pom.xml)}"
[ -n "$VERSION" ] || { echo "[build] No se pudo leer la versión de pom.xml" >&2; exit 1; }
DESCRIPTION="$(sed -n 's/.*<description>\([^<]*\)<\/description>.*/\1/p' pom.xml | head -1)"
JAR_OUT="target/${NAME}-${VERSION}.jar"
echo "[build] ${NAME} ${VERSION}"

clean_old_jars() {
  mkdir -p target
  find target -maxdepth 1 -name "${NAME}-*.jar" ! -name "${NAME}-${VERSION}.jar" -delete
}

if [ -x ./mvnw ]; then
  clean_old_jars
  ./mvnw -q -DskipTests package
  echo "[build] OK (mvnw) -> ${JAR_OUT}"; exit 0
fi
if command -v mvn >/dev/null 2>&1; then
  clean_old_jars
  mvn -q -DskipTests package
  echo "[build] OK (mvn) -> ${JAR_OUT}"; exit 0
fi

echo "[build] Maven no encontrado -> javac"
M2="${M2_REPO:-$HOME/.m2/repository}"
[ -d "$M2" ] || { echo "[build] ERROR: $M2 no existe" >&2; exit 1; }

winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
SEP=":"; command -v cygpath >/dev/null 2>&1 && SEP=";"

# Every cached jar (paper-api + Adventure + optional hooks such as WorldGuard, MythicMobs, Citizens, Oraxen)
CP=""
while IFS= read -r jar; do CP+="$(winpath "$jar")$SEP"; done \
  < <(find "$M2" -name "*.jar" ! -name "*-sources.jar" ! -name "*-javadoc.jar")

BUILD="target/local-build"
rm -rf "$BUILD"
mkdir -p "$BUILD/classes" "$BUILD/stubs-src" "$BUILD/stubs"

# Compile-only stubs for provided APIs that may not be cached (never packaged in the jar)
if ! find "$M2" -path "*com/zaxxer/HikariCP*" -name "*.jar" | grep -q .; then
  mkdir -p "$BUILD/stubs-src/com/zaxxer/hikari"
  cat > "$BUILD/stubs-src/com/zaxxer/hikari/HikariConfig.java" <<'EOF'
package com.zaxxer.hikari;
public class HikariConfig { public void setPoolName(String s){} public void setDriverClassName(String s){} public void setJdbcUrl(String s){} public void setMaximumPoolSize(int i){} public void setConnectionInitSql(String s){} public void setUsername(String s){} public void setPassword(String s){} public void setConnectionTimeout(long l){} }
EOF
  cat > "$BUILD/stubs-src/com/zaxxer/hikari/HikariDataSource.java" <<'EOF'
package com.zaxxer.hikari;
public class HikariDataSource implements AutoCloseable { public HikariDataSource(HikariConfig c){} public java.sql.Connection getConnection() throws java.sql.SQLException { throw new java.sql.SQLException("stub"); } public void close(){} }
EOF
  echo "[build] HikariCP no está en ~/.m2 -> stub de compilación"
fi
if ! find "$M2" -path "*MilkBowl/VaultAPI*" -name "*.jar" | grep -q .; then
  mkdir -p "$BUILD/stubs-src/net/milkbowl/vault/economy"
  cat > "$BUILD/stubs-src/net/milkbowl/vault/economy/EconomyResponse.java" <<'EOF'
package net.milkbowl.vault.economy;
public class EconomyResponse { public boolean transactionSuccess(){ return false; } }
EOF
  cat > "$BUILD/stubs-src/net/milkbowl/vault/economy/Economy.java" <<'EOF'
package net.milkbowl.vault.economy;
public interface Economy { EconomyResponse depositPlayer(org.bukkit.OfflinePlayer p, double a); String format(double a); }
EOF
  echo "[build] VaultAPI no está en ~/.m2 -> stub de compilación"
fi
STUBS=()
while IFS= read -r f; do STUBS+=("$f"); done < <(find "$BUILD/stubs-src" -name "*.java")
if (( ${#STUBS[@]} > 0 )); then
  javac --release 21 -proc:none -nowarn -encoding UTF-8 -d "$(winpath "$BUILD/stubs")" -cp "$CP" "${STUBS[@]}"
  CP+="$(winpath "$BUILD/stubs")$SEP"
fi

SOURCES=()
while IFS= read -r f; do SOURCES+=("$f"); done < <(find src/main/java -name "*.java")
echo "[build] Compilando ${#SOURCES[@]} clases"
javac --release 21 -proc:none -encoding UTF-8 -Xlint:all -Xlint:-deprecation -Xlint:-removal -Xlint:-serial \
  -Xlint:-processing -Xlint:-classfile -Xlint:-options -Xlint:-path \
  -d "$(winpath "$BUILD/classes")" -cp "$CP" "${SOURCES[@]}"

cp -r src/main/resources/. "$BUILD/classes/"
sed -i "s|\${project.version}|${VERSION}|g; s|\${project.description}|${DESCRIPTION}|g" "$BUILD/classes/plugin.yml"
cp LICENSE "$BUILD/classes/LICENSE"

JAR_TOOL="$(command -v jar 2>/dev/null || true)"
if [ -z "$JAR_TOOL" ]; then
  JHOME="${JAVA_HOME:-$(java -XshowSettings:properties -version 2>&1 | sed -n 's/^ *java.home = //p' | tr -d '\r')}"
  for candidate in "$JHOME/bin/jar" "$JHOME/bin/jar.exe" /c/Program\ Files/Java/*/bin/jar.exe; do
    if [ -f "$candidate" ]; then JAR_TOOL="$candidate"; fi
  done
fi
[ -n "$JAR_TOOL" ] || { echo "[build] Compiló bien, pero no se encontró la herramienta 'jar' (define JAVA_HOME)" >&2; exit 1; }

clean_old_jars
rm -f "$JAR_OUT"
"$JAR_TOOL" --create --file "$(winpath "$JAR_OUT")" -C "$(winpath "$BUILD/classes")" .
echo "[build] OK (javac) -> ${JAR_OUT} ($(du -k "$JAR_OUT" | cut -f1) KB)"
