package br.com.brasilinterface.crypto;

import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.function.Supplier;

/**
 * Runs a check of untrusted input on a thread with a stack of its own.
 *
 * <p>The libraries read deep nesting, which overflows a small stack. An overflow while a class of a library loads
 * breaks that class until the program ends, so neither the check nor its constants load on the stack of the caller.
 */
final class OwnStack {
  private static final long STACK_BYTES = 1_048_576;

  private OwnStack() {}

  static <T> T call(String name, Supplier<T> check) {
    try {
      return CompletableFuture.supplyAsync(check, task -> new Thread(null, task, name, STACK_BYTES).start()).join();
    } catch (CompletionException ex) {
      if (ex.getCause() instanceof BrasilInterfaceCryptoException known) throw known;
      if (ex.getCause() instanceof Error fatal) throw fatal;
      throw ex;
    }
  }
}
