# Builds the Flutter web app and the Java engine server, then runs the server,
# which serves the web build and answers the /api/ engine and online-play calls.
# Used by Railway (or any Docker host). Railway sets PORT; the server binds 0.0.0.0.

# 1) Flutter web build
FROM ghcr.io/cirruslabs/flutter:stable AS web
WORKDIR /src/app
COPY app/pubspec.yaml app/pubspec.lock ./
RUN flutter pub get
COPY app/ ./
RUN flutter build web --release

# 2) Compile the engine + server
FROM eclipse-temurin:17-jdk AS engine
WORKDIR /src
COPY engine ./engine
RUN mkdir -p /out && javac --release 11 -d /out $(find engine/src/main/java engine/src/server/java -name '*.java')

# 3) Small runtime image
FROM eclipse-temurin:17-jre
WORKDIR /srv
COPY --from=engine /out ./classes
COPY --from=web /src/app/build/web ./web
ENV PORT=8080
EXPOSE 8080
CMD ["sh", "-c", "exec java -cp classes com.insidechess.server.WebServer \"$PORT\" web 0.0.0.0"]
