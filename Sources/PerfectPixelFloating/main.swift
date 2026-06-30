import AppKit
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
    panel.minSize = NSSize(width: 280, height: 220)

    super.init(window: panel)

    overlayView.onRequestOpenImage = { [weak self] in
      self?.openImage()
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

final class OverlayView: NSView {
  var onRequestOpenImage: (() -> Void)?
  var onClickThroughChanged: ((Bool) -> Void)?
  var onRequestClose: (() -> Void)?

  private(set) var controlsWidth: CGFloat = 280
  private let imageCanvasView = NSView()
  private let controlsView = NSStackView()
  private let imageView = NSImageView()
  private let imageMaskLayer = CAShapeLayer()
  private let revealSlider = RevealSliderView()
  private let handleView = DragHandleView()
  private let titleLabel = NSTextField(labelWithString: "PerfectPixel Floating")
  private let hintLabel = NSTextField(labelWithString: "Drop a design image")
  private let openButton = NSButton(title: "Open", target: nil, action: nil)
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

  // MARK: - Hit testing: redirect image area clicks to self for dragging

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let hitView = super.hitTest(point) else { return nil }
    let localPoint = convert(point, from: nil)
    // 点击在 controlsView 内 → 正常交给子控件处理
    if controlsView.frame.contains(localPoint) {
      return hitView
    }
    if hitView === revealSlider {
      return hitView
    }
    // 点击在图片区域 → 让 OverlayView 自己处理（拖动窗口用）
    return self
  }

  func shouldReceiveMouse(at windowPoint: NSPoint) -> Bool {
    let localPoint = convert(windowPoint, from: nil)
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

    let currentLocation = NSEvent.mouseLocation
    let dx = currentLocation.x - startLocation.x
    let dy = currentLocation.y - startLocation.y
    window?.setFrameOrigin(NSPoint(x: startFrame.origin.x + dx, y: startFrame.origin.y + dy))
  }

  override func mouseUp(with event: NSEvent) {
    dragStartScreenLocation = nil
    dragStartFrame = nil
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

    imageNaturalSize = image.size
    imageView.image = image
    hintLabel.isHidden = true
    revealFraction = 0
    revealSlider.value = 0
    revealSlider.isHidden = false
    titleLabel.stringValue = url.lastPathComponent
    if window?.frame.size.width == 720 && window?.frame.size.height == 520 {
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

    controlsView.addArrangedSubview(buttonRow([openButton, fitButton, closeButton], fillsBackground: true))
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
      height: max(imageSize.height, 220)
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
