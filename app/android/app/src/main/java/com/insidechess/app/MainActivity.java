package com.insidechess.app;

import android.os.Handler;
import android.os.Looper;
import androidx.annotation.NonNull;
import com.insidechess.engine.EngineApi;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Connects the Flutter UI to the Java chess engine.
 *
 * <ul>
 *   <li>Method channel {@code insidechess/engine}: describe, validateFen, trace, search, stop, clear.
 *   <li>Event channel {@code insidechess/search}: streams search progress ("info") and results
 *       ("done").
 * </ul>
 *
 * The search runs on the engine's own thread; describe and trace run on a worker thread so the UI
 * thread never blocks. Results are always delivered back on the main thread, as Flutter requires.
 */
public class MainActivity extends FlutterActivity {
  private static final String METHODS = "insidechess/engine";
  private static final String EVENTS = "insidechess/search";

  private final EngineApi engine = new EngineApi();
  private final ExecutorService worker = Executors.newSingleThreadExecutor();
  private final Handler main = new Handler(Looper.getMainLooper());
  private EventChannel.EventSink sink;

  @Override
  public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
    super.configureFlutterEngine(flutterEngine);
    BinaryMessenger messenger = flutterEngine.getDartExecutor().getBinaryMessenger();
    new MethodChannel(messenger, METHODS).setMethodCallHandler(this::onMethodCall);
    new EventChannel(messenger, EVENTS)
        .setStreamHandler(
            new EventChannel.StreamHandler() {
              @Override
              public void onListen(Object arguments, EventChannel.EventSink events) {
                sink = events;
              }

              @Override
              public void onCancel(Object arguments) {
                sink = null;
              }
            });
  }

  @Override
  protected void onDestroy() {
    engine.shutdown();
    worker.shutdownNow();
    super.onDestroy();
  }

  private void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
    switch (call.method) {
      case "describe":
        runInBackground(result, () -> EngineApi.describe(call.argument("fen"), moves(call)));
        break;
      case "validateFen":
        result.success(EngineApi.validateFen(call.argument("fen")));
        break;
      case "trace":
        runInBackground(
            result, () -> EngineApi.trace(call.argument("fen"), moves(call), intArg(call, "depth")));
        break;
      case "search":
        engine.startSearch(
            intArg(call, "id"),
            call.argument("fen"),
            moves(call),
            intArg(call, "maxDepth"),
            intArg(call, "timeMs"),
            intArg(call, "multiPV"),
            this::emit);
        result.success(null);
        break;
      case "stop":
        engine.stop();
        result.success(null);
        break;
      case "clear":
        engine.clear();
        result.success(null);
        break;
      default:
        result.notImplemented();
    }
  }

  private interface Job {
    Object run();
  }

  private void runInBackground(MethodChannel.Result result, Job job) {
    worker.execute(
        () -> {
          try {
            Object value = job.run();
            main.post(() -> result.success(value));
          } catch (RuntimeException e) {
            main.post(() -> result.error("engine", e.getMessage(), null));
          }
        });
  }

  private void emit(Map<String, Object> event) {
    main.post(
        () -> {
          if (sink != null) sink.success(event);
        });
  }

  @SuppressWarnings("unchecked")
  private static List<String> moves(MethodCall call) {
    List<String> moves = call.argument("moves");
    return moves != null ? moves : java.util.Collections.<String>emptyList();
  }

  private static int intArg(MethodCall call, String name) {
    Number n = call.argument(name);
    return n == null ? 0 : n.intValue();
  }
}
