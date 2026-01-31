
import 'dart:async';
import 'dart:developer';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scan_barcode_app/coordinates_translator.dart';
import 'package:scan_barcode_app/image_utils.dart';
import 'package:scan_barcode_app/ios_styled_button.dart';
import 'package:vibration/vibration.dart';
import 'package:image/image.dart' as img;

class BarcodeScannerView extends StatefulWidget {
  const BarcodeScannerView({
    super.key,
    required this.onDetected
  });
  final Function(Barcode barcode) onDetected;

  @override
  State<BarcodeScannerView> createState() => BarcodeScannerViewState();
}

class BarcodeScannerViewState extends State<BarcodeScannerView> with SingleTickerProviderStateMixin {

  final _defaultFrameBarcodeSize = Size(200, 200);
  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  final _cameraIndex = 0;
  final _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  // Reactive state
  final _frameRect = ValueNotifier<Rect?>(null);
  final _barcodeFrameBytes = ValueNotifier<Uint8List?>(null);
  final _focusPointVisible = ValueNotifier<bool>(false);
  final _setFocusPoint = ValueNotifier<Offset>(Offset.zero);
  
  bool _isProcessing = false;
  Barcode? _barcode;
  bool _isBarcodeCaptured = false;
  InputImageRotation? _inputImageRotation;
  Size? _cameraLayoutSize;
  double _currentZoomLevel = 1.0;
  double _maxZoomLevel = 1.0;
  Timer? _hideFocusPointTimer;
  

  late AnimationController _focusAnimationController;
  late Animation<double> _scaleAnimation;
  
  late final BarcodeScanner _barcodeScanner;

  @override
  void initState() {
    super.initState();
    _barcodeScanner = BarcodeScanner(formats: [BarcodeFormat.all]);
    _initialize();
  }

  void _initialize() async {
    if (_cameras.isEmpty) {
      _cameras = await availableCameras();
    }
    _startLiveFeed(_cameras[_cameraIndex]);
    _focusAnimationController = AnimationController(
      duration: Duration(milliseconds: 300),
      vsync: this,
    );
    _scaleAnimation = Tween<double>(begin: 1.3, end: 1.0).animate(
      CurvedAnimation(parent: _focusAnimationController, curve: Curves.easeOut)
    );
  }

  @override
  void dispose() {

    _controller?.dispose();
    _barcodeScanner.close();
    _hideFocusPointTimer?.cancel();
    _barcodeFrameBytes.dispose();
    _frameRect.dispose();
    _focusPointVisible.dispose();
    _setFocusPoint.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {

    log("Rebuild()...");

    if (_cameras.isEmpty ||
        _controller == null ||
        _controller?.value.isInitialized == false) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final size = MediaQuery.of(context).size;
    final scale = 1 / (_controller!.value.aspectRatio * size.aspectRatio);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Camera preview with smooth scaling
        Transform.scale(
          scale: scale,
          child: GestureDetector(
            onTapUp: _onCameraViewTap,
            child: Center(
              child: CameraPreview(
                _controller!,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return _buildBarcodeOverlay(constraints);
                  },
                ),
              ),
            ),
          ),
        ),

        ValueListenableBuilder(
          valueListenable: _setFocusPoint, 
          builder: (context, value, child) {
            return Positioned(
              left: _setFocusPoint.value.dx - 50,
              top: _setFocusPoint.value.dy - 50,
              width: 100,
              height: 100,
              child: ValueListenableBuilder(
                valueListenable: _focusPointVisible,
                builder: (context, value, child) {
                  return IgnorePointer(
                    ignoring: !_focusPointVisible.value,
                    child: GestureDetector(
                      onTap: _keepFocusPointAlive,
                      child: AnimatedOpacity(
                        duration: Duration(milliseconds: 200),
                        opacity: _focusPointVisible.value ? 1 : 0,
                        child: ScaleTransition(
                          scale: _scaleAnimation,
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(width: .5,color: Colors.amber),
                              // borderRadius: BorderRadius.circular(2.0),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),

        Positioned(
          bottom: 100,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 40,
            children: [
              IOSStyledButton(
                onClick: _toggleFlash,
                child: Container(
                  color: Colors.transparent,
                  width: 70,
                  height: 70,
                  child: Center(
                    child: Column(
                      spacing: 6,
                      mainAxisSize: MainAxisSize.min,
                      children : [
                        Transform.scale(
                          scale: 1.3,
                          child: Image.asset(
                            "assets/icon_flash.png",
                            height: 25,
                            fit: BoxFit.fitHeight,
                          ),
                        ),
                        Text(
                          "Flash",
                          style: TextStyle(
                            fontSize: 12.0,
                            color: Colors.white
                          ),
                        )
                      ]
                    ),
                  ),
                ), 
              ),
              IOSStyledButton(
                onClick: _handleUploadBarcode,
                child: Container(
                  color: Colors.transparent,
                  width: 70,
                  height: 70,
                  child: Center(
                    child: Column(
                      spacing: 6,
                      mainAxisSize: MainAxisSize.min,
                      children : [
                        Image.asset(
                          "assets/icon_upload_qr.png",
                          height: 25,
                          fit: BoxFit.fitHeight,
                        ),
                        Text(
                          "Upload QR",
                          style: TextStyle(
                            fontSize: 12.0,
                            color: Colors.white
                          ),
                        )
                      ]
                    ),
                  ),
                ), 
              )
            ],
          ),
        )
      ],
    );
  }

  // Future<void> _setFocusPointCamera(Offset offset,{
  //   FocusMode mode = FocusMode.auto
  // }) async {
  //   try {
  //     await _controller?.setFocusMode(mode);
  //     await _controller!.setFocusPoint(offset);
  //     // await _controller!.setExposurePoint(offset);
  //     log("_setFocusPointCamera done...");
  //   } catch (e) {
  //     log('Error : $e');
  //   }
  // }

  void _onCameraViewTap(TapUpDetails details) {

    log("_onCameraViewTap()");

    final RenderBox renderBox = context.findRenderObject() as RenderBox;
    final Offset localPosition = renderBox.globalToLocal(details.globalPosition);
    final Size size = renderBox.size;
    
    final double x = localPosition.dx / size.width;
    final double y = localPosition.dy / size.height;
    
    _setFocusPoint.value = localPosition;
    _focusPointVisible.value = true;
    _focusAnimationController.forward(from: 0.0);
    
    _controller!.setFocusPoint(Offset(x, y));
    _keepFocusPointAlive();
  }

  void _keepFocusPointAlive(){
    _hideFocusPointTimer?.cancel();
    _hideFocusPointTimer =Timer(const Duration(seconds: 3), () {
      _focusPointVisible.value = false;
    });
  }

  Widget _buildBarcodeOverlay(BoxConstraints constraints) {
    _cameraLayoutSize ??= Size(constraints.maxWidth,constraints.maxHeight);
    return Stack(
      children: [

        ValueListenableBuilder(
          valueListenable: _barcodeFrameBytes, 
          builder: (context, value, child) {
            if(_barcodeFrameBytes.value == null){
              return SizedBox.shrink();
            } 
            return Image.memory(
              _barcodeFrameBytes.value!,
              fit: BoxFit.cover,
            );
          },
        ),
        ValueListenableBuilder(
          valueListenable: _frameRect, 
          builder: (context, value, child) {
            return BarcodeFrameDetectView(
              isBarcodeCaptured: _isBarcodeCaptured,
              rect: _frameRect.value ?? _defaultBarcodeRect(),
              barcode: _barcode,
            );
          },
        )
        
      ],
    );
  }

  Future<List<Barcode>> _startDetectBarcodeImage(
    InputImage inputImage, 
    Future<InputImage?> Function() grayScaleWithRotationInputImage
  ) async {
    List<Barcode> barcodes = await _barcodeScanner.processImage(inputImage);
    if(barcodes.isEmpty){
      final img = await grayScaleWithRotationInputImage();
      if(img != null){
        barcodes = await _barcodeScanner.processImage(img);
      }
    }
    return barcodes;
  }

  Future<void> _handleUploadBarcode() async {

    await _pauseCamera();

    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
    );
    
    if (file == null) {
      _resumeCamera();
      return;
    }

    

    File? tempFile;
    List<Barcode> barcodes = [];
    try {
      final sourceFile = File(file.path);
      final inputImage = InputImage.fromFile(sourceFile);
      barcodes = await _startDetectBarcodeImage(
        inputImage, 
        () async {
          log("Apply grayscale and rotation....");
          try {
            final Uint8List imageBytes = await sourceFile.readAsBytes();
            img.Image? image = img.decodeImage(imageBytes);
            if (image == null) return null;
            
            image = img.bakeOrientation(image);
            final grayScaleImg = img.grayscale(image);
            final rotateGrayScaleImg = img.copyRotate(grayScaleImg, angle: 90);
            
            final encodedBytes = Uint8List.fromList(
              img.encodeJpg(rotateGrayScaleImg)
            );
            
            final tempDir = await getTemporaryDirectory();
            final tempPath = '${tempDir.path}/scan_${DateTime.now().millisecondsSinceEpoch}.jpg';
            tempFile = File(tempPath);
            await tempFile!.writeAsBytes(encodedBytes);
            
            final inputImage = InputImage.fromFile(tempFile!);
            return inputImage;
          } catch (e) {
            _showToast("Error: $e");
            return null;
          }
        },
      );

    } catch (e) {
      log("Error scanning barcode: $e");
      _showToast("Error scanning QR Code");
    } finally {
      // Cleanup temp file
      final isFileExist = await tempFile?.exists();
      if (isFileExist == true) {
        await tempFile!.delete();
      }
      
      // Handle results
      if (barcodes.isEmpty) {
        _showToast("Invalid QR Code");
        await _resumeCamera();
      } else {
        _barcode = barcodes.first;
        // if (mounted) {
        //   Navigator.pop(context, _barcode);
        // }
        Vibration.vibrate();
        widget.onDetected(_barcode!);
      }
    }
  }

  Future<void> _pauseCamera() async {
    if (_controller != null && _controller!.value.isInitialized) {
      if (_controller!.value.isStreamingImages) {
      await _controller!.stopImageStream();
    }
    if (_controller!.value.isPreviewPaused == false) {
      await _controller!.pausePreview();
    }
    }
    
  }

  Future<void> _resumeCamera() async {
    if (_controller != null && _controller!.value.isInitialized) {
      if (_controller!.value.isPreviewPaused) {
        await _controller!.resumePreview();
        await Future.delayed(const Duration(milliseconds: 100));
      }
      
      if (!_controller!.value.isStreamingImages) {
        _isProcessing = false;
        _controller!.startImageStream(_processCameraImage);
      }
      if (mounted) {
        setState(() {});
      }
    }
  }


  Rect _defaultBarcodeRect(){
    return Rect.fromLTWH(
      _cameraLayoutSize!.width / 2 - _defaultFrameBarcodeSize.width/2,
      _cameraLayoutSize!.height / 2 - _defaultFrameBarcodeSize.height/2,
      _defaultFrameBarcodeSize.width,
      _defaultFrameBarcodeSize.height,
    );
  }

  Rect _calculateBarcodeRect() {
    
    Rect rect = getRect(
      _barcode!.boundingBox,
      _controller!.value.previewSize!,
      _inputImageRotation!,
      CameraLensDirection.back,
      _cameraLayoutSize!,
    );
    
    return Rect.fromLTWH(
      rect.left - 10,
      rect.top - 10,
      rect.width + 20,
      rect.height + 20,
    );
  }

  Future<void> _startLiveFeed(CameraDescription camera) async {

    _controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid 
          ? ImageFormatGroup.nv21 
          : ImageFormatGroup.bgra8888,
    );

    await _controller?.initialize();
    
    
    _maxZoomLevel = await _controller!.getMaxZoomLevel();
    
    if (!mounted) return;
    
    await _controller!.startImageStream(_processCameraImage);
    setState(() {});

    try {
      await _controller?.setFocusMode(FocusMode.auto);
      await _controller?.setFocusPoint(const Offset(0.5, 0.5));
    } catch (e) {
      log("Error : $e");
    }

  }

  void _processCameraImage(CameraImage image) async {
    if (_isProcessing) return;

    _isProcessing = true;

    try {
      final inputImage = _inputImageFromCameraImage(image);
      if (inputImage == null) {
        _isProcessing = false;
        return;
      }
      final barcodes = await _barcodeScanner.processImage(inputImage);
      _inputImageRotation = inputImage.metadata!.rotation;

      if (barcodes.isNotEmpty) {

        final bx = barcodes.first.boundingBox;

        double barcodeArea = bx.width * bx.height;
        final frameArea = image.width * image.height;
        double percentage = barcodeArea / frameArea;

        // Increase accuracy
        if(percentage < .01 && (_currentZoomLevel + .5) <= _maxZoomLevel){
          _currentZoomLevel += .5;
          await _controller!.setZoomLevel(_currentZoomLevel);
          await Future.delayed(const Duration(milliseconds: 100));
          _isProcessing = false;
          return;
        }

        Vibration.vibrate();
        
        _controller!.stopImageStream();
        _controller!.pausePreview();

        _barcodeFrameBytes.value = await ImageUtils.captureFrameAsPng(
          cameraImage: image,
          rotation: _getCameraRotation()
        );
        
        await Future.delayed(const Duration(milliseconds: 50));
        _barcode = barcodes.first;
        _frameRect.value = _calculateBarcodeRect();

        await Future.delayed(const Duration(milliseconds: 200));
        _isBarcodeCaptured = true;
        _frameRect.value = _defaultBarcodeRect();

        await Future.delayed(const Duration(milliseconds: 300));
        widget.onDetected(_barcode!);

      }
    } catch (e) {
      log('Error processing image: $e');
    } finally {
      _isProcessing = false;
    }
  }

  int _getCameraRotation() {
    final camera = _cameras[_cameraIndex];
    return camera.sensorOrientation;
  }

  InputImage? _inputImageFromCameraImage(CameraImage image) {
    final camera = _cameras[_cameraIndex];
    final sensorOrientation = camera.sensorOrientation;
    InputImageRotation? rotation;
    
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(sensorOrientation);
    } else if (Platform.isAndroid) {
      final deviceOrientation = _controller!.value.deviceOrientation;
      var rotationCompensation = _orientations[deviceOrientation] ?? 0;

      if (camera.lensDirection == CameraLensDirection.front) {
        rotationCompensation = (sensorOrientation + rotationCompensation) % 360;
      } else {
        rotationCompensation = (sensorOrientation - rotationCompensation + 360) % 360;
      }
      rotation = InputImageRotationValue.fromRawValue(rotationCompensation);
    }

    if (rotation == null) return null;

    if (Platform.isAndroid) {
      return ImageUtils.buildAndroidInputImage(image, rotation);
    }

    return ImageUtils.buildIOSInputImage(image, rotation);
  }

  void _showToast(String message,{
    bool success = false
  }) {
    Fluttertoast.showToast(
      msg: message,
      toastLength: Toast.LENGTH_SHORT,
      gravity: ToastGravity.CENTER,
      timeInSecForIosWeb: 1,
      backgroundColor: success ? Colors.green : Colors.red,
      textColor: Colors.white,
      fontSize: 12.0
    );
  }
  Future<void> _toggleFlash() async {
    final currentFlashMode = _controller!.value.flashMode;
    if (currentFlashMode == FlashMode.torch) {
      await _controller!.setFlashMode(FlashMode.off);
    } else {
      await _controller!.setFlashMode(FlashMode.torch);
    }
  }
  
}


class BarcodeFrameDetectView extends StatelessWidget {
  const BarcodeFrameDetectView({
    super.key, 
    required this.rect, 
    required this.isBarcodeCaptured, 
    this.barcode
  });

  final Rect rect;
  final bool isBarcodeCaptured;
  final Barcode? barcode;

  bool get isQrCode => barcode?.format == BarcodeFormat.qrCode;

  @override
  Widget build(BuildContext context) {
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOutCubic,
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: (barcode == null || isQrCode) 
        ? rect.height
        : rect.width * .5,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.all(15.0),
        curve: Curves.easeInOutCubic,
        decoration: BoxDecoration(
          image: DecorationImage(
            image: AssetImage("assets/barcode_frame_scanner.png"),
            fit: BoxFit.fill
          )
        ),
        clipBehavior: Clip.antiAlias,
        child: AnimatedOpacity(
          duration: Duration(milliseconds: 200),
          opacity: isBarcodeCaptured ? 1.0 : 0.0,
          child: (barcode == null || barcode!.format == BarcodeFormat.qrCode)
            ? ClipRRect(
                borderRadius: BorderRadius.circular(8.0),
                child: Image.asset(
                  'assets/qrcode.png',
                  fit: BoxFit.fitWidth,
                ),
              )
            : Image.asset(
                'assets/barcode.png',
                fit: BoxFit.fitWidth,
              )
        ),
      ),
    );
  }
}



// class CornerBorderShape extends ShapeBorder {
//   final double borderWidth;
//   final double cornerLength;
//   final double borderRadius;
//   final Color color;

//   const CornerBorderShape({
//     this.borderWidth = 5,
//     this.cornerLength = 20,
//     this.borderRadius = 0,
//     this.color = Colors.white,
//   });

//   @override
//   EdgeInsetsGeometry get dimensions => EdgeInsets.all(borderWidth);

//   @override
//   Path getInnerPath(Rect rect, {TextDirection? textDirection}) {
//     return Path()..addRect(rect);
//   }

//   @override
//   Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
//     return Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(borderRadius)));
//   }

//   @override
//   void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
//     log("paint()...");
//     final paint = Paint()
//       ..color = color
//       ..strokeWidth = borderWidth
//       ..style = PaintingStyle.stroke
//       ..strokeCap = StrokeCap.round;

//     // Top-left corner
//     canvas.drawPath(
//       Path()
//         ..moveTo(rect.left + cornerLength, rect.top)
//         ..lineTo(rect.left + borderRadius, rect.top)
//         ..arcToPoint(
//           Offset(rect.left, rect.top + borderRadius),
//           radius: Radius.circular(borderRadius),
//           clockwise: false,
//         )
//         ..lineTo(rect.left, rect.top + cornerLength),
//       paint,
//     );

//     // Top-right corner
//     canvas.drawPath(
//       Path()
//         ..moveTo(rect.right - cornerLength, rect.top)
//         ..lineTo(rect.right - borderRadius, rect.top)
//         ..arcToPoint(
//           Offset(rect.right, rect.top + borderRadius),
//           radius: Radius.circular(borderRadius),
//         )
//         ..lineTo(rect.right, rect.top + cornerLength),
//       paint,
//     );

//     // Bottom-left corner
//     canvas.drawPath(
//       Path()
//         ..moveTo(rect.left, rect.bottom - cornerLength)
//         ..lineTo(rect.left, rect.bottom - borderRadius)
//         ..arcToPoint(
//           Offset(rect.left + borderRadius, rect.bottom),
//           radius: Radius.circular(borderRadius),
//           clockwise: false,
//         )
//         ..lineTo(rect.left + cornerLength, rect.bottom),
//       paint,
//     );

//     // Bottom-right corner
//     canvas.drawPath(
//       Path()
//         ..moveTo(rect.right, rect.bottom - cornerLength)
//         ..lineTo(rect.right, rect.bottom - borderRadius)
//         ..arcToPoint(
//           Offset(rect.right - borderRadius, rect.bottom),
//           radius: Radius.circular(borderRadius),
//         )
//         ..lineTo(rect.right - cornerLength, rect.bottom),
//       paint,
//     );
//   }

//   @override
//   ShapeBorder scale(double t) => this;

// }


Rect getRect(
  Rect rect,
  Size imageSize,
  InputImageRotation rotation,
  CameraLensDirection cameraLensDirection,
  Size layoutSize,
) {
  final left = translateX(
    rect.left,
    layoutSize,
    imageSize,
    rotation,
    cameraLensDirection,
  );
  final top = translateY(
    rect.top,
    layoutSize,
    imageSize,
    rotation,
    cameraLensDirection,
  );
  final right = translateX(
    rect.right,
    layoutSize,
    imageSize,
    rotation,
    cameraLensDirection,
  );
  final bottom = translateY(
    rect.bottom,
    layoutSize,
    imageSize,
    rotation,
    cameraLensDirection,
  );

  return Rect.fromLTRB(left, top, right, bottom);
}
