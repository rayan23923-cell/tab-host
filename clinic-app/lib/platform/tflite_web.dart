/// Browser stand-in for tflite_flutter's [Interpreter]. [fromAsset] always throws, so nothing
/// below it is ever reached; the members exist only so the shared code type-checks.
class Interpreter {
  Interpreter._();

  static Future<Interpreter> fromAsset(String assetName, {Object? options}) async {
    throw UnsupportedError('On-device AI models are not available in the web version');
  }

  List<Tensor> getInputTensors() => const [];
  List<Tensor> getOutputTensors() => const [];
  void run(Object input, Object output) => throw UnsupportedError('Not available on web');
  void close() {}
}

class Tensor {
  const Tensor(this.shape);
  final List<int> shape;
}

extension ListShape on List {
  List reshape<T>(List<int> shape) => throw UnsupportedError('Not available on web');
}
