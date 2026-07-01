import AppKit
import Security
import UniformTypeIdentifiers

final class PerfectPixelFloatingApp: NSObject, NSApplicationDelegate {
  private var statusItem: NSStatusItem!
  private var overlayController: OverlayWindowController!

  func applicationDidFinishLaunching(_ notification: Notification) {
    overlayController = OverlayWindowController()
    overlayController.showWindow(nil)
    configureStatusItem()
  }

  private func configureStatusItem() {
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let button = statusItem.button {
      button.image = NSImage(named: "AppIcon") ?? NSImage(named: NSImage.Name("AppIcon.png"))
      button.image?.size = NSSize(width: 18, height: 18)
      button.image?.isTemplate = false
      button.toolTip = "PerfectPixel Floating"
    }

    let menu = NSMenu()
    menu.addItem(NSMenuItem(title: "Show Overlay", action: #selector(showOverlay), keyEquivalent: ""))
    menu.addItem(NSMenuItem(title: "Open Image...", action: #selector(openImage), keyEquivalent: "o"))
    menu.addItem(NSMenuItem(title: "Open Figma...", action: #selector(openFigma), keyEquivalent: "f"))
    menu.addItem(NSMenuItem(title: "Toggle Click-Through", action: #selector(toggleClickThrough), keyEquivalent: "t"))
    menu.addItem(NSMenuItem(title: "Reset Overlay", action: #selector(resetOverlay), keyEquivalent: "r"))
    menu.addItem(.separator())
    menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
    menu.items.forEach { $0.target = self }
    statusItem.menu = menu
  }

  @objc private func showOverlay() {
    overlayController.showWindow(nil)
    overlayController.window?.orderFrontRegardless()
  }

  @objc private func openImage() {
    overlayController.openImage()
  }

  @objc private func openFigma() {
    overlayController.openFigma()
  }

  @objc private func toggleClickThrough() {
    overlayController.toggleClickThrough()
  }

  @objc private func resetOverlay() {
    overlayController.resetOverlay()
  }

  @objc private func quit() {
    NSApplication.shared.terminate(nil)
  }
}

final class OverlayWindowController: NSWindowController {
  private let overlayView = OverlayView()
  private let figmaClient = FigmaClient()
  private let tokenStore = KeychainTokenStore()
  private var figmaImportController: FigmaImportWindowController?
  private var figmaImportRequestID = 0
  private var clickThroughMonitor: Any?

  init() {
    let panel = NSPanel(
      contentRect: NSRect(x: 180, y: 180, width: 720, height: 520),
      styleMask: [.borderless, .resizable, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.title = "PerfectPixel Floating"
    panel.level = .floating
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.isMovableByWindowBackground = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    panel.contentView = overlayView
    panel.minSize = NSSize(width: 180, height: 140)

    super.init(window: panel)

    overlayView.onRequestOpenImage = { [weak self] in
      self?.openImage()
    }
    overlayView.onRequestOpenFigma = { [weak self] in
      self?.openFigma()
    }
    overlayView.onClickThroughChanged = { [weak self] enabled in
      self?.updateClickThrough(enabled)
    }
    overlayView.onRequestClose = { [weak self] in
      self?.window?.orderOut(nil)
    }
  }

  required init?(coder: NSCoder) {
    nil
  }

  override func showWindow(_ sender: Any?) {
    super.showWindow(sender)
    window?.orderFrontRegardless()
  }

  // MARK: - Click-through with control panel awareness

  private func updateClickThrough(_ enabled: Bool) {
    if enabled {
      // 开启穿透：先不忽略事件，等鼠标移动时判断区域
      window?.ignoresMouseEvents = false
      startClickThroughMonitor()
    } else {
      stopClickThroughMonitor()
      window?.ignoresMouseEvents = false
    }
  }

  private func startClickThroughMonitor() {
    stopClickThroughMonitor()
    clickThroughMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] event in
      self?.handleClickThroughEvent(event)
      return event
    }
  }

  private func stopClickThroughMonitor() {
    if let monitor = clickThroughMonitor {
      NSEvent.removeMonitor(monitor)
      clickThroughMonitor = nil
    }
  }

  private func handleClickThroughEvent(_ event: NSEvent) {
    guard overlayView.isClickThrough, let window = window else { return }

    // 将鼠标位置转换到窗口坐标系
    let mouseRect = NSRect(origin: NSEvent.mouseLocation, size: .zero)
    let windowPoint = window.convertFromScreen(mouseRect).origin

    if overlayView.shouldReceiveMouse(at: windowPoint) {
      // 鼠标在控制面板或顶部对比滑块上 → 不穿透，允许交互
      window.ignoresMouseEvents = false
    } else {
      // 鼠标在图片区域 → 穿透
      window.ignoresMouseEvents = true
    }
  }

  func openImage() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType.png, UTType.jpeg, UTType.gif, UTType.tiff, UTType.bmp, UTType.heic, UTType.webP]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.begin { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      self?.overlayView.loadImage(from: url)
      self?.window?.ignoresMouseEvents = false
      self?.window?.orderFrontRegardless()
    }
  }

  func openFigma() {
    window?.ignoresMouseEvents = false
    showWindow(nil)

    if let existingController = figmaImportController {
      presentFigmaDialog(existingController)
      return
    }

    let importController = FigmaImportWindowController(savedToken: tokenStore.loadToken())
    importController.onImport = { [weak self, weak importController] urlString, token, shouldSaveToken in
      guard let importController else { return }
      self?.importFigmaNode(urlString: urlString, token: token, shouldSaveToken: shouldSaveToken, dialog: importController)
    }
    importController.onCancel = { [weak self, weak importController] in
      guard let importController else { return }
      self?.closeFigmaDialog(importController)
    }
    importController.onClosed = { [weak self, weak importController] in
      guard let self, let importController, self.figmaImportController === importController else { return }
      self.invalidateFigmaDialog(importController)
      self.figmaImportController = nil
    }

    figmaImportController = importController
    presentFigmaDialog(importController)
  }

  private func presentFigmaDialog(_ importController: FigmaImportWindowController) {
    guard let dialogWindow = importController.window else { return }
    if let parentFrame = window?.frame {
      dialogWindow.setFrameOrigin(NSPoint(
        x: parentFrame.midX - dialogWindow.frame.width / 2,
        y: parentFrame.midY - dialogWindow.frame.height / 2
      ))
    }
    NSApp.activate(ignoringOtherApps: true)
    dialogWindow.level = .floating
    dialogWindow.makeKeyAndOrderFront(nil)
    importController.focusURLField()
  }

  private func importFigmaNode(urlString: String, token: String, shouldSaveToken: Bool, dialog: FigmaImportWindowController) {
    let reference: FigmaNodeReference
    do {
      reference = try FigmaNodeReference.parse(urlString)
    } catch {
      dialog.showError(error.localizedDescription)
      return
    }

    let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedToken.isEmpty else {
      dialog.showError(FigmaImportError.missingToken.localizedDescription)
      return
    }

    dialog.setLoading(true, message: "Importing Figma node...")
    figmaImportRequestID += 1
    let requestID = figmaImportRequestID
    figmaClient.downloadNodeImage(reference: reference, token: trimmedToken) { [weak self, weak dialog] result in
      DispatchQueue.main.async {
        guard let self, let dialog else { return }
        guard self.figmaImportController === dialog, self.figmaImportRequestID == requestID else { return }
        dialog.setLoading(false, message: "")

        switch result {
        case .success(let image):
          if shouldSaveToken {
            do {
              try self.tokenStore.saveToken(trimmedToken)
            } catch {
              dialog.showError("Imported image, but token could not be saved.")
              return
            }
          } else {
            self.tokenStore.deleteToken()
          }

          self.overlayView.loadImage(image, title: "Figma \(reference.nodeId)", shouldFit: false)
          self.window?.ignoresMouseEvents = false
          self.window?.orderFrontRegardless()
          self.closeFigmaDialog(dialog)
        case .failure(let error):
          dialog.showError(error.localizedDescription)
        }
      }
    }
  }

  private func closeFigmaDialog(_ dialog: FigmaImportWindowController) {
    if figmaImportController === dialog {
      invalidateFigmaDialog(dialog)
      figmaImportController = nil
    }
    dialog.close()
  }

  private func invalidateFigmaDialog(_ dialog: FigmaImportWindowController) {
    figmaImportRequestID += 1
    dialog.onImport = nil
    dialog.onCancel = nil
    dialog.onClosed = nil
    dialog.setLoading(false, message: "")
  }

  func toggleClickThrough() {
    overlayView.setClickThrough(!overlayView.isClickThrough)
  }

  func resetOverlay() {
    stopClickThroughMonitor()
    overlayView.reset()
    window?.setFrame(NSRect(x: 180, y: 180, width: 720, height: 520), display: true)
    window?.ignoresMouseEvents = false
    window?.orderFrontRegardless()
  }
}

let app = NSApplication.shared
let delegate = PerfectPixelFloatingApp()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

enum ResizeDirection {
  case top, bottom, left, right
  case topLeft, topRight, bottomLeft, bottomRight
}

private final class OverlayImageView: NSImageView {
  override var intrinsicContentSize: NSSize {
    NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
  }
}

final class OverlayView: NSView {
  var onRequestOpenImage: (() -> Void)?
  var onRequestOpenFigma: (() -> Void)?
  var onClickThroughChanged: ((Bool) -> Void)?
  var onRequestClose: (() -> Void)?

  private(set) var controlsWidth: CGFloat = 280
  private let imageCanvasView = NSView()
  private let controlsView = NSStackView()
  private let imageView = OverlayImageView()
  private let imageMaskLayer = CAShapeLayer()
  private let revealSlider = RevealSliderView()
  private let handleView = DragHandleView()
  private let titleLabel = NSTextField(labelWithString: "PerfectPixel Floating")
  private let hintLabel = NSTextField(labelWithString: "Drop a design image")
  private let openButton = NSButton(title: "Open", target: nil, action: nil)
  private let figmaButton = NSButton(title: "Figma", target: nil, action: nil)
  private let lockButton = NSButton(checkboxWithTitle: "Lock", target: nil, action: nil)
  private let clickThroughButton = NSButton(checkboxWithTitle: "Click-through", target: nil, action: nil)
  private let fitButton = NSButton(title: "Fit", target: nil, action: nil)
  private let closeButton = NSButton(title: "Close", target: nil, action: nil)
  private let opacitySlider = NSSlider(value: 0.55, minValue: 0.05, maxValue: 1.0, target: nil, action: nil)
  private let rotationSlider = NSSlider(value: 0, minValue: -180, maxValue: 180, target: nil, action: nil)
  private let opacityValue = NSTextField(labelWithString: "55%")
  private let rotationValue = NSTextField(labelWithString: "0 deg")
  private var imageNaturalSize: NSSize = .zero
  private var revealFraction: CGFloat = 0

  private(set) var isClickThrough = false
  private var isLocked = false
  private let resizeEdgeThickness: CGFloat = 12
  private var resizeDirection: ResizeDirection?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.borderWidth = 1
    layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
    layer?.backgroundColor = NSColor.black.withAlphaComponent(0.08).cgColor

    registerForDraggedTypes([.fileURL])
    configureImageView()
    configureControls()
    configureHandle()
    handleView.canDrag = { [weak self] in
      self?.isLocked == false
    }
    applyVisualState()
  }

  required init?(coder: NSCoder) {
    nil
  }

  override var acceptsFirstResponder: Bool {
    true
  }

  override func layout() {
    super.layout()
    updateRevealMask()
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    .copy
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard
      let item = sender.draggingPasteboard.pasteboardItems?.first,
      let value = item.string(forType: .fileURL),
      let url = URL(string: value)
    else {
      return false
    }
    loadImage(from: url)
    return true
  }

  // MARK: - Hit testing: resize zones first, then controls, then dragging

  override func hitTest(_ point: NSPoint) -> NSView? {
    let localPoint = convert(point, from: nil)

    // 1. 边缘缩放区域 → 优先处理窗口缩放（无论子视图如何）
    if resizeDirectionAt(localPoint) != nil {
      return self
    }

    // 2. 必须在 bounds 内才继续
    guard bounds.contains(localPoint) else { return nil }

    // 3. 尝试子视图命中测试
    if let hitView = super.hitTest(point) {
      // 控件区域 → 交给子控件（按钮、滑块等）
      if controlsView.frame.contains(localPoint) {
        return hitView
      }
      // revealSlider → 交给它处理
      if hitView === revealSlider {
        return hitView
      }
    }

    // 4. 图片区域或空白区域 → 交给 OverlayView（用于拖动窗口）
    return self
  }

  func shouldReceiveMouse(at windowPoint: NSPoint) -> Bool {
    let localPoint = convert(windowPoint, from: nil)
    if resizeDirectionAt(localPoint) != nil {
      return true
    }
    if controlsView.frame.contains(localPoint) {
      return true
    }

    let sliderFrame = revealSlider.convert(revealSlider.bounds, to: self).insetBy(dx: -8, dy: -8)
    return !revealSlider.isHidden && sliderFrame.contains(localPoint)
  }

  private var dragStartScreenLocation: NSPoint?
  private var dragStartFrame: NSRect?

  override func mouseDown(with event: NSEvent) {
    if isLocked {
      super.mouseDown(with: event)
      return
    }
    window?.makeKey()
    dragStartScreenLocation = NSEvent.mouseLocation
    dragStartFrame = window?.frame
    resizeDirection = resizeDirectionAt(convert(event.locationInWindow, from: nil))
  }

  override func mouseDragged(with event: NSEvent) {
    guard
      !isLocked,
      let startLocation = dragStartScreenLocation,
      let startFrame = dragStartFrame
    else {
      super.mouseDragged(with: event)
      return
    }

    if let direction = resizeDirection {
      resizeWindow(direction: direction, from: startFrame, startLocation: startLocation)
      return
    }

    let currentLocation = NSEvent.mouseLocation
    let dx = currentLocation.x - startLocation.x
    let dy = currentLocation.y - startLocation.y
    window?.setFrameOrigin(NSPoint(x: startFrame.origin.x + dx, y: startFrame.origin.y + dy))
  }

  override func mouseUp(with event: NSEvent) {
    dragStartScreenLocation = nil
    dragStartFrame = nil
    resizeDirection = nil
  }

  // MARK: - Resize & Cursor

  private func resizeDirectionAt(_ point: NSPoint) -> ResizeDirection? {
    let t = resizeEdgeThickness
    let nearLeft = point.x < t
    let nearRight = point.x > bounds.width - t
    let nearTop = point.y > bounds.height - t
    let nearBottom = point.y < t

    if nearTop && nearLeft { return .topLeft }
    if nearTop && nearRight { return .topRight }
    if nearBottom && nearLeft { return .bottomLeft }
    if nearBottom && nearRight { return .bottomRight }
    if nearTop { return .top }
    if nearBottom { return .bottom }
    if nearLeft { return .left }
    if nearRight { return .right }
    return nil
  }

  private func resizeWindow(direction: ResizeDirection, from startFrame: NSRect, startLocation: NSPoint) {
    let currentLocation = NSEvent.mouseLocation
    let dx = currentLocation.x - startLocation.x
    let dy = currentLocation.y - startLocation.y
    let minSize = window?.minSize ?? NSSize(width: 180, height: 140)

    var newFrame = startFrame
    switch direction {
    case .left:
      newFrame.origin.x += dx
      newFrame.size.width = max(startFrame.width - dx, minSize.width)
    case .right:
      newFrame.size.width = max(startFrame.width + dx, minSize.width)
    case .bottom:
      newFrame.origin.y += dy
      newFrame.size.height = max(startFrame.height - dy, minSize.height)
    case .top:
      newFrame.size.height = max(startFrame.height + dy, minSize.height)
    case .topLeft:
      newFrame.origin.x += dx
      newFrame.size.width = max(startFrame.width - dx, minSize.width)
      newFrame.size.height = max(startFrame.height + dy, minSize.height)
    case .topRight:
      newFrame.size.width = max(startFrame.width + dx, minSize.width)
      newFrame.size.height = max(startFrame.height + dy, minSize.height)
    case .bottomLeft:
      newFrame.origin.x += dx
      newFrame.size.width = max(startFrame.width - dx, minSize.width)
      newFrame.origin.y += dy
      newFrame.size.height = max(startFrame.height - dy, minSize.height)
    case .bottomRight:
      newFrame.size.width = max(startFrame.width + dx, minSize.width)
      newFrame.origin.y += dy
      newFrame.size.height = max(startFrame.height - dy, minSize.height)
    }

    window?.setFrame(newFrame, display: true)
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach { removeTrackingArea($0) }
    let options: NSTrackingArea.Options = [.mouseMoved, .activeAlways, .inVisibleRect]
    addTrackingArea(NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil))
  }

  override func mouseMoved(with event: NSEvent) {
    let localPoint = convert(event.locationInWindow, from: nil)
    if let direction = resizeDirectionAt(localPoint) {
      setResizeCursor(for: direction)
    } else {
      NSCursor.arrow.set()
    }
  }

  private func setResizeCursor(for direction: ResizeDirection) {
    switch direction {
    case .top, .bottom: NSCursor.resizeUpDown.set()
    case .left, .right: NSCursor.resizeLeftRight.set()
    case .topLeft, .bottomRight:
      NSCursor.crosshair.set()
    case .topRight, .bottomLeft:
      NSCursor.crosshair.set()
    }
  }

  // MARK: - Keyboard

  override func keyDown(with event: NSEvent) {
    guard !isLocked else {
      super.keyDown(with: event)
      return
    }

    let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
    var frame = window?.frame ?? .zero

    switch event.keyCode {
    case 123:
      frame.origin.x -= step
    case 124:
      frame.origin.x += step
    case 125:
      frame.origin.y -= step
    case 126:
      frame.origin.y += step
    case 53:
      setClickThrough(false)
    default:
      super.keyDown(with: event)
      return
    }

    window?.setFrame(frame, display: true)
  }

  func loadImage(from url: URL) {
    guard let image = NSImage(contentsOf: url) else {
      NSSound.beep()
      return
    }

    loadImage(image, title: url.lastPathComponent, shouldFit: false)
  }

  func loadImage(_ image: NSImage, title: String, shouldFit: Bool) {
    imageNaturalSize = image.size
    imageView.image = image
    hintLabel.isHidden = true
    revealFraction = 0
    revealSlider.value = 0
    revealSlider.isHidden = false
    titleLabel.stringValue = title
    if shouldFit {
      fitToImage()
    }
    applyVisualState()
  }

  func setClickThrough(_ enabled: Bool) {
    isClickThrough = enabled
    clickThroughButton.state = enabled ? .on : .off
    onClickThroughChanged?(enabled)
    applyVisualState()
  }

  func reset() {
    imageView.image = nil
    imageNaturalSize = .zero
    revealFraction = 0
    revealSlider.value = 0
    revealSlider.isHidden = true
    titleLabel.stringValue = "PerfectPixel Floating"
    hintLabel.isHidden = false
    opacitySlider.doubleValue = 0.55
    rotationSlider.doubleValue = 0
    lockButton.state = .off
    clickThroughButton.state = .off
    isLocked = false
    setClickThrough(false)
    applyVisualState()
  }

  private func configureImageView() {
    imageCanvasView.translatesAutoresizingMaskIntoConstraints = false
    imageCanvasView.wantsLayer = true
    imageCanvasView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.08).cgColor
    imageCanvasView.layer?.cornerRadius = 10
    addSubview(imageCanvasView)

    imageView.translatesAutoresizingMaskIntoConstraints = false
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.wantsLayer = true
    imageCanvasView.addSubview(imageView)

    revealSlider.translatesAutoresizingMaskIntoConstraints = false
    revealSlider.isHidden = true
    revealSlider.onValueChanged = { [weak self] value in
      self?.revealFraction = value
      self?.updateRevealMask()
    }
    imageCanvasView.addSubview(revealSlider)

    hintLabel.translatesAutoresizingMaskIntoConstraints = false
    hintLabel.textColor = NSColor.white.withAlphaComponent(0.85)
    hintLabel.font = .systemFont(ofSize: 18, weight: .semibold)
    imageCanvasView.addSubview(hintLabel)

    NSLayoutConstraint.activate([
      imageCanvasView.leadingAnchor.constraint(equalTo: leadingAnchor),
      imageCanvasView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -controlsWidth),
      imageCanvasView.topAnchor.constraint(equalTo: topAnchor),
      imageCanvasView.bottomAnchor.constraint(equalTo: bottomAnchor),

      imageView.leadingAnchor.constraint(equalTo: imageCanvasView.leadingAnchor),
      imageView.trailingAnchor.constraint(equalTo: imageCanvasView.trailingAnchor),
      imageView.topAnchor.constraint(equalTo: imageCanvasView.topAnchor),
      imageView.bottomAnchor.constraint(equalTo: imageCanvasView.bottomAnchor),

      revealSlider.leadingAnchor.constraint(equalTo: imageCanvasView.leadingAnchor, constant: 18),
      revealSlider.trailingAnchor.constraint(equalTo: imageCanvasView.trailingAnchor, constant: -18),
      revealSlider.topAnchor.constraint(equalTo: imageCanvasView.topAnchor, constant: 12),
      revealSlider.heightAnchor.constraint(equalToConstant: 30),

      hintLabel.centerXAnchor.constraint(equalTo: imageCanvasView.centerXAnchor),
      hintLabel.centerYAnchor.constraint(equalTo: imageCanvasView.centerYAnchor),
    ])
  }

  private func configureHandle() {
    handleView.translatesAutoresizingMaskIntoConstraints = false
    handleView.wantsLayer = true
    handleView.layer?.cornerRadius = 8
    handleView.layer?.backgroundColor = NSColor(calibratedWhite: 0.18, alpha: 0.95).cgColor
    controlsView.addArrangedSubview(handleView)

    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    titleLabel.textColor = NSColor.white
    titleLabel.font = .systemFont(ofSize: 12, weight: .bold)
    titleLabel.lineBreakMode = .byTruncatingMiddle
    handleView.addSubview(titleLabel)

    NSLayoutConstraint.activate([
      handleView.heightAnchor.constraint(equalToConstant: 38),

      titleLabel.leadingAnchor.constraint(equalTo: handleView.leadingAnchor, constant: 12),
      titleLabel.trailingAnchor.constraint(equalTo: handleView.trailingAnchor, constant: -12),
      titleLabel.centerYAnchor.constraint(equalTo: handleView.centerYAnchor),
    ])
  }

  private func configureControls() {
    controlsView.translatesAutoresizingMaskIntoConstraints = false
    controlsView.orientation = .vertical
    controlsView.alignment = .leading
    controlsView.spacing = 12
    controlsView.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
    controlsView.wantsLayer = true
    controlsView.layer?.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 0.92).cgColor
    controlsView.layer?.cornerRadius = 10
    addSubview(controlsView)

    openButton.target = self
    openButton.action = #selector(openImage)
    figmaButton.target = self
    figmaButton.action = #selector(openFigma)
    fitButton.target = self
    fitButton.action = #selector(fitToImageAction)
    closeButton.target = self
    closeButton.action = #selector(closeOverlay)
    lockButton.target = self
    lockButton.action = #selector(toggleLock)
    lockButton.attributedTitle = NSAttributedString(
      string: "Lock",
      attributes: [
        .foregroundColor: NSColor.white,
        .font: NSFont.systemFont(ofSize: 13, weight: .medium)
      ]
    )
    clickThroughButton.target = self
    clickThroughButton.action = #selector(toggleClickThrough)
    clickThroughButton.attributedTitle = NSAttributedString(
      string: "Click-through",
      attributes: [
        .foregroundColor: NSColor.white,
        .font: NSFont.systemFont(ofSize: 13, weight: .medium)
      ]
    )

    [opacitySlider, rotationSlider].forEach {
      $0.target = self
      $0.action = #selector(sliderChanged)
    }

    controlsView.addArrangedSubview(buttonRow([openButton, figmaButton, fitButton, closeButton], fillsBackground: true))
    controlsView.addArrangedSubview(buttonRow([lockButton, clickThroughButton], fillsBackground: false))
    controlsView.addArrangedSubview(sliderRow(label: "Opacity", slider: opacitySlider, value: opacityValue))
    controlsView.addArrangedSubview(sliderRow(label: "Rotate", slider: rotationSlider, value: rotationValue))

    NSLayoutConstraint.activate([
      controlsView.leadingAnchor.constraint(equalTo: imageCanvasView.trailingAnchor),
      controlsView.trailingAnchor.constraint(equalTo: trailingAnchor),
      controlsView.topAnchor.constraint(equalTo: topAnchor),
      controlsView.bottomAnchor.constraint(equalTo: bottomAnchor),
      controlsView.widthAnchor.constraint(equalToConstant: controlsWidth),
    ])
  }

  private func buttonRow(_ buttons: [NSButton], fillsBackground: Bool) -> NSStackView {
    let row = NSStackView(views: buttons)
    row.translatesAutoresizingMaskIntoConstraints = false
    row.orientation = .horizontal
    row.spacing = 8
    row.distribution = .fillEqually
    row.widthAnchor.constraint(equalToConstant: controlsWidth - 28).isActive = true
    buttons.forEach {
      styleControlButton($0, fillsBackground: fillsBackground)
    }
    return row
  }

  private func styleControlButton(_ button: NSButton, fillsBackground: Bool) {
    button.bezelStyle = .rounded
    button.controlSize = .small
    button.font = .systemFont(ofSize: 12, weight: .medium)
    button.attributedTitle = NSAttributedString(
      string: button.title,
      attributes: [
        .foregroundColor: NSColor.white,
        .font: NSFont.systemFont(ofSize: 12, weight: .medium)
      ]
    )

    guard fillsBackground else { return }

    button.isBordered = false
    button.wantsLayer = true
    button.layer?.cornerRadius = 6
    button.layer?.masksToBounds = true
    button.layer?.backgroundColor = NSColor(calibratedWhite: 0.24, alpha: 1).cgColor
    button.layer?.borderWidth = 1
    button.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
  }

  private func sliderRow(label: String, slider: NSSlider, value: NSTextField) -> NSStackView {
    let labelView = NSTextField(labelWithString: label)
    labelView.textColor = NSColor.white.withAlphaComponent(0.9)
    labelView.font = .systemFont(ofSize: 12, weight: .medium)
    labelView.widthAnchor.constraint(equalToConstant: 54).isActive = true

    value.textColor = NSColor.white
    value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    value.alignment = .right
    value.widthAnchor.constraint(equalToConstant: 50).isActive = true

    let row = NSStackView(views: [labelView, slider, value])
    row.translatesAutoresizingMaskIntoConstraints = false
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 8
    row.widthAnchor.constraint(equalToConstant: controlsWidth - 28).isActive = true
    return row
  }

  @objc private func openImage() {
    onRequestOpenImage?()
  }

  @objc private func openFigma() {
    onRequestOpenFigma?()
  }

  @objc private func fitToImageAction() {
    fitToImage()
  }

  @objc private func closeOverlay() {
    onRequestClose?()
  }

  @objc private func toggleLock() {
    isLocked = lockButton.state == .on
    applyVisualState()
  }

  @objc private func toggleClickThrough() {
    setClickThrough(clickThroughButton.state == .on)
  }

  @objc private func sliderChanged() {
    applyVisualState()
  }

  private func fitToImage() {
    guard imageNaturalSize != .zero, let screenFrame = window?.screen?.visibleFrame else { return }
    let maxSize = NSSize(width: screenFrame.width * 0.72 - controlsWidth, height: screenFrame.height * 0.72)
    let ratio = min(maxSize.width / imageNaturalSize.width, maxSize.height / imageNaturalSize.height, 1)
    window?.setContentSize(contentSize(forImageSize: NSSize(width: imageNaturalSize.width * ratio, height: imageNaturalSize.height * ratio)))
    applyVisualState()
  }

  private func contentSize(forImageSize imageSize: NSSize) -> NSSize {
    NSSize(
      width: imageSize.width + controlsWidth,
      height: max(imageSize.height, 140)
    )
  }

  private func applyVisualState() {
    let opacity = opacitySlider.doubleValue
    let rotation = rotationSlider.doubleValue

    imageView.alphaValue = CGFloat(opacity)
    if imageNaturalSize != .zero {
      imageView.layer?.setAffineTransform(CGAffineTransform(
        rotationAngle: CGFloat(rotation * .pi / 180)
      ))
    } else {
      imageView.layer?.setAffineTransform(.identity)
    }

    opacityValue.stringValue = "\(Int(opacity * 100))%"
    rotationValue.stringValue = "\(Int(rotation)) deg"

    handleView.layer?.backgroundColor = isLocked
      ? NSColor(calibratedRed: 0.85, green: 0.35, blue: 0.3, alpha: 0.9).cgColor
      : NSColor(calibratedWhite: 0.18, alpha: 0.95).cgColor
    layer?.borderColor = isClickThrough
      ? NSColor.systemGreen.withAlphaComponent(0.6).cgColor
      : NSColor.white.withAlphaComponent(0.24).cgColor
    updateRevealMask()
  }

  private func updateRevealMask() {
    guard imageNaturalSize != .zero, revealFraction > 0 else {
      imageView.layer?.mask = nil
      return
    }

    let bounds = imageView.bounds
    let revealWidth = bounds.width * min(max(revealFraction, 0), 1)
    let visibleRect = CGRect(x: revealWidth, y: 0, width: max(bounds.width - revealWidth, 0), height: bounds.height)
    imageMaskLayer.frame = bounds
    imageMaskLayer.path = CGPath(rect: visibleRect, transform: nil)
    imageMaskLayer.fillColor = NSColor.black.cgColor
    imageView.layer?.mask = imageMaskLayer
  }
}

final class DragHandleView: NSView {
  var canDrag: (() -> Bool)?
  private var dragStartScreenLocation: NSPoint?
  private var dragStartFrame: NSRect?

  override func mouseDown(with event: NSEvent) {
    guard canDrag?() != false else {
      super.mouseDown(with: event)
      return
    }
    window?.makeKey()
    dragStartScreenLocation = NSEvent.mouseLocation
    dragStartFrame = window?.frame
  }

  override func mouseDragged(with event: NSEvent) {
    guard
      canDrag?() != false,
      let startLocation = dragStartScreenLocation,
      let startFrame = dragStartFrame
    else {
      super.mouseDragged(with: event)
      return
    }

    let currentLocation = NSEvent.mouseLocation
    let dx = currentLocation.x - startLocation.x
    let dy = currentLocation.y - startLocation.y
    window?.setFrameOrigin(NSPoint(x: startFrame.origin.x + dx, y: startFrame.origin.y + dy))
  }

  override func mouseUp(with event: NSEvent) {
    dragStartScreenLocation = nil
    dragStartFrame = nil
  }
}

final class RevealSliderView: NSView {
  var onValueChanged: ((CGFloat) -> Void)?
  var value: CGFloat = 0 {
    didSet {
      value = min(max(value, 0), 1)
      needsDisplay = true
    }
  }

  override var acceptsFirstResponder: Bool {
    true
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)

    let trackHeight: CGFloat = 6
    let knobSize: CGFloat = 20
    let trackRect = NSRect(
      x: knobSize / 2,
      y: (bounds.height - trackHeight) / 2,
      width: bounds.width - knobSize,
      height: trackHeight
    )
    let knobX = trackRect.minX + trackRect.width * value
    let revealRect = NSRect(
      x: trackRect.minX,
      y: trackRect.minY,
      width: max(knobX - trackRect.minX, 0),
      height: trackRect.height
    )

    NSColor.black.withAlphaComponent(0.42).setFill()
    NSBezierPath(roundedRect: trackRect, xRadius: trackHeight / 2, yRadius: trackHeight / 2).fill()

    NSColor.systemGreen.withAlphaComponent(0.85).setFill()
    NSBezierPath(roundedRect: revealRect, xRadius: trackHeight / 2, yRadius: trackHeight / 2).fill()

    NSColor.systemGreen.withAlphaComponent(0.95).setStroke()
    let linePath = NSBezierPath()
    linePath.lineWidth = 2
    linePath.move(to: NSPoint(x: knobX, y: bounds.minY + 2))
    linePath.line(to: NSPoint(x: knobX, y: bounds.maxY - 2))
    linePath.stroke()

    let knobRect = NSRect(x: knobX - knobSize / 2, y: (bounds.height - knobSize) / 2, width: knobSize, height: knobSize)
    NSColor(calibratedWhite: 0.08, alpha: 0.94).setFill()
    NSBezierPath(ovalIn: knobRect).fill()
    NSColor.white.withAlphaComponent(0.92).setStroke()
    let knobPath = NSBezierPath(ovalIn: knobRect.insetBy(dx: 1, dy: 1))
    knobPath.lineWidth = 1.5
    knobPath.stroke()
  }

  override func mouseDown(with event: NSEvent) {
    updateValue(with: event)
  }

  override func mouseDragged(with event: NSEvent) {
    updateValue(with: event)
  }

  private func updateValue(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    let knobInset: CGFloat = 10
    let usableWidth = max(bounds.width - knobInset * 2, 1)
    value = (point.x - knobInset) / usableWidth
    onValueChanged?(value)
  }
}

struct FigmaNodeReference {
  let fileKey: String
  let nodeId: String

  static func parse(_ rawValue: String) throws -> FigmaNodeReference {
    let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let components = URLComponents(string: trimmed),
          let host = components.host?.lowercased(),
          host == "figma.com" || host.hasSuffix(".figma.com") else {
      throw FigmaImportError.invalidURL
    }

    let pathParts = components.path.split(separator: "/").map(String.init)
    guard let kindIndex = pathParts.firstIndex(where: { $0 == "design" || $0 == "file" }),
          pathParts.indices.contains(kindIndex + 1) else {
      throw FigmaImportError.missingFileKey
    }

    let fileKey = pathParts[kindIndex + 1]
    guard !fileKey.isEmpty else {
      throw FigmaImportError.missingFileKey
    }

    guard let rawNodeId = components.queryItems?.first(where: { $0.name == "node-id" })?.value,
          !rawNodeId.isEmpty else {
      throw FigmaImportError.missingNodeId
    }

    return FigmaNodeReference(fileKey: fileKey, nodeId: rawNodeId.replacingOccurrences(of: "-", with: ":"))
  }
}

enum FigmaImportError: LocalizedError {
  case invalidURL
  case missingFileKey
  case missingNodeId
  case missingToken
  case unauthorized
  case renderFailed
  case missingRenderedImage
  case downloadFailed
  case imageDecodeFailed
  case keychainSaveFailed
  case network(Error)

  var errorDescription: String? {
    switch self {
    case .invalidURL:
      return "Enter a valid Figma node URL."
    case .missingFileKey:
      return "The Figma URL is missing a file key."
    case .missingNodeId:
      return "The Figma URL must include a selected node id."
    case .missingToken:
      return "Enter a Figma personal access token."
    case .unauthorized:
      return "Figma rejected the token. Check that it is valid and has access to this file."
    case .renderFailed:
      return "Figma could not render this node."
    case .missingRenderedImage:
      return "Figma did not return an image for this node."
    case .downloadFailed:
      return "The rendered Figma image could not be downloaded."
    case .imageDecodeFailed:
      return "The downloaded Figma image could not be opened."
    case .keychainSaveFailed:
      return "The Figma token could not be saved to Keychain."
    case .network(let error):
      return error.localizedDescription
    }
  }
}

final class FigmaClient {
  private struct ImagesResponse: Decodable {
    let images: [String: String?]
    let err: String?
  }

  func downloadNodeImage(reference: FigmaNodeReference, token: String, completion: @escaping (Result<NSImage, Error>) -> Void) {
    fetchImageURL(reference: reference, token: token) { result in
      switch result {
      case .success(let imageURL):
        self.downloadImage(from: imageURL, completion: completion)
      case .failure(let error):
        completion(.failure(error))
      }
    }
  }

  private func fetchImageURL(reference: FigmaNodeReference, token: String, completion: @escaping (Result<URL, Error>) -> Void) {
    var components = URLComponents()
    components.scheme = "https"
    components.host = "api.figma.com"
    components.path = "/v1/images/\(reference.fileKey)"
    components.queryItems = [
      URLQueryItem(name: "ids", value: reference.nodeId),
      URLQueryItem(name: "format", value: "png"),
      URLQueryItem(name: "scale", value: "1"),
    ]

    guard let url = components.url else {
      completion(.failure(FigmaImportError.invalidURL))
      return
    }

    var request = URLRequest(url: url)
    request.setValue(token, forHTTPHeaderField: "X-Figma-Token")

    URLSession.shared.dataTask(with: request) { data, response, error in
      if let error {
        completion(.failure(FigmaImportError.network(error)))
        return
      }

      if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
        completion(.failure(FigmaImportError.unauthorized))
        return
      }

      guard let data else {
        completion(.failure(FigmaImportError.renderFailed))
        return
      }

      do {
        let decoded = try JSONDecoder().decode(ImagesResponse.self, from: data)
        if decoded.err != nil {
          completion(.failure(FigmaImportError.renderFailed))
          return
        }
        guard let rawImageURL = decoded.images[reference.nodeId] ?? nil,
              let imageURL = URL(string: rawImageURL) else {
          completion(.failure(FigmaImportError.missingRenderedImage))
          return
        }
        completion(.success(imageURL))
      } catch {
        completion(.failure(FigmaImportError.renderFailed))
      }
    }.resume()
  }

  private func downloadImage(from url: URL, completion: @escaping (Result<NSImage, Error>) -> Void) {
    URLSession.shared.dataTask(with: url) { data, response, error in
      if let error {
        completion(.failure(FigmaImportError.network(error)))
        return
      }

      if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
        completion(.failure(FigmaImportError.downloadFailed))
        return
      }

      guard let data else {
        completion(.failure(FigmaImportError.downloadFailed))
        return
      }
      guard let image = NSImage(data: data) else {
        completion(.failure(FigmaImportError.imageDecodeFailed))
        return
      }
      completion(.success(image))
    }.resume()
  }
}

final class KeychainTokenStore {
  private let service = "PerfectPixelFloating"
  private let account = "figma-token"

  func loadToken() -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]

    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess,
          let data = item as? Data,
          let token = String(data: data, encoding: .utf8) else {
      return nil
    }
    return token
  }

  func saveToken(_ token: String) throws {
    let data = Data(token.utf8)
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]

    let attributes: [String: Any] = [
      kSecValueData as String: data,
    ]

    let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecSuccess {
      return
    }

    if status == errSecItemNotFound {
      var addQuery = query
      addQuery[kSecValueData as String] = data
      let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
      guard addStatus == errSecSuccess else {
        throw FigmaImportError.keychainSaveFailed
      }
      return
    }

    throw FigmaImportError.keychainSaveFailed
  }

  func deleteToken() {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    SecItemDelete(query as CFDictionary)
  }
}

final class EditingShortcutPanel: NSPanel {
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    guard flags.contains(.command),
          !flags.contains(.control),
          !flags.contains(.option),
          let key = event.charactersIgnoringModifiers?.lowercased() else {
      return super.performKeyEquivalent(with: event)
    }

    let action: Selector?
    switch key {
    case "x":
      action = #selector(NSText.cut(_:))
    case "c":
      action = #selector(NSText.copy(_:))
    case "v":
      action = #selector(NSText.paste(_:))
    case "a":
      action = #selector(NSText.selectAll(_:))
    case "z":
      action = flags.contains(.shift) ? Selector(("redo:")) : Selector(("undo:"))
    default:
      action = nil
    }

    guard let action else {
      return super.performKeyEquivalent(with: event)
    }

    return NSApp.sendAction(action, to: nil, from: self) || super.performKeyEquivalent(with: event)
  }
}

final class FigmaImportWindowController: NSWindowController {
  var onImport: ((String, String, Bool) -> Void)?
  var onCancel: (() -> Void)?
  var onClosed: (() -> Void)?

  private let urlField = NSTextField()
  private let tokenField = NSSecureTextField()
  private let saveTokenButton = NSButton(checkboxWithTitle: "Save token in Keychain", target: nil, action: nil)
  private let messageLabel = NSTextField(labelWithString: "")
  private let importButton = NSButton(title: "Import", target: nil, action: nil)
  private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)

  init(savedToken: String?) {
    let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 220))
    let panel = EditingShortcutPanel(
      contentRect: contentView.frame,
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    panel.title = "Open Figma Node"
    panel.contentView = contentView
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false

    super.init(window: panel)

    configure(savedToken: savedToken)
    panel.delegate = self
  }

  required init?(coder: NSCoder) {
    nil
  }

  func showError(_ message: String) {
    messageLabel.textColor = NSColor.systemRed
    messageLabel.stringValue = message
  }

  func setLoading(_ loading: Bool, message: String) {
    importButton.isEnabled = !loading
    cancelButton.isEnabled = true
    urlField.isEnabled = !loading
    tokenField.isEnabled = !loading
    saveTokenButton.isEnabled = !loading
    messageLabel.textColor = NSColor.secondaryLabelColor
    messageLabel.stringValue = message
  }

  func focusURLField() {
    window?.makeFirstResponder(urlField)
  }

  private func configure(savedToken: String?) {
    guard let contentView = window?.contentView else { return }

    let titleLabel = NSTextField(labelWithString: "Import a selected Figma node")
    titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)

    let urlLabel = NSTextField(labelWithString: "Node URL")
    let tokenLabel = NSTextField(labelWithString: "Token")

    urlField.placeholderString = "https://www.figma.com/design/...?...node-id=1-2"
    tokenField.placeholderString = "Figma personal access token"
    tokenField.stringValue = savedToken ?? ""

    saveTokenButton.target = self
    saveTokenButton.state = .on

    messageLabel.lineBreakMode = .byWordWrapping
    messageLabel.maximumNumberOfLines = 2
    messageLabel.textColor = NSColor.secondaryLabelColor

    importButton.target = self
    importButton.action = #selector(importPressed)
    importButton.keyEquivalent = "\r"
    cancelButton.target = self
    cancelButton.action = #selector(cancelPressed)
    cancelButton.keyEquivalent = "\u{1b}"

    [titleLabel, urlLabel, urlField, tokenLabel, tokenField, saveTokenButton, messageLabel, importButton, cancelButton].forEach {
      $0.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview($0)
    }

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
      titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
      titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 18),

      urlLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      urlLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 18),
      urlLabel.widthAnchor.constraint(equalToConstant: 70),

      urlField.leadingAnchor.constraint(equalTo: urlLabel.trailingAnchor, constant: 10),
      urlField.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      urlField.centerYAnchor.constraint(equalTo: urlLabel.centerYAnchor),

      tokenLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      tokenLabel.topAnchor.constraint(equalTo: urlLabel.bottomAnchor, constant: 16),
      tokenLabel.widthAnchor.constraint(equalTo: urlLabel.widthAnchor),

      tokenField.leadingAnchor.constraint(equalTo: tokenLabel.trailingAnchor, constant: 10),
      tokenField.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      tokenField.centerYAnchor.constraint(equalTo: tokenLabel.centerYAnchor),

      saveTokenButton.leadingAnchor.constraint(equalTo: tokenField.leadingAnchor),
      saveTokenButton.topAnchor.constraint(equalTo: tokenField.bottomAnchor, constant: 12),

      messageLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      messageLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      messageLabel.topAnchor.constraint(equalTo: saveTokenButton.bottomAnchor, constant: 14),

      cancelButton.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      cancelButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -18),
      importButton.trailingAnchor.constraint(equalTo: cancelButton.leadingAnchor, constant: -10),
      importButton.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),
    ])
  }

  @objc private func importPressed() {
    onImport?(urlField.stringValue, tokenField.stringValue, saveTokenButton.state == .on)
  }

  @objc private func cancelPressed() {
    onCancel?()
  }
}

extension FigmaImportWindowController: NSWindowDelegate {
  func windowWillClose(_ notification: Notification) {
    onClosed?()
  }
}
