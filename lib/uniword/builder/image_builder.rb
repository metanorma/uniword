# frozen_string_literal: true

require "digest"
require "stringio"

module Uniword
  module Builder
    # Builds images as Drawing elements for embedding in documents.
    #
    # Supports both inline (flowing with text) and anchor (floating/positioned)
    # images, with proper OOXML Picture chain:
    #   Drawing → Inline/Anchor → Graphic → GraphicData → Picture
    #     → NonVisualPictureProperties
    #     → PictureBlipFill → Blip
    #     → PictureShapeProperties → Transform2D
    #
    # @example Add an inline image to a paragraph
    #   para << Builder.image('photo.png', width: 500_000, height: 300_000)
    #
    # @example Add a floating image
    #   para << Builder.image('logo.png', width: 200_000, height: 200_000,
    #                         floating: true, align: :right)
    #
    # @example Add an image via RunBuilder
    #   run = RunBuilder.new.drawing(ImageBuilder.create_drawing('photo.png'))
    class ImageBuilder
      # Picture namespace URI for GraphicData
      PIC_URI = "http://schemas.openxmlformats.org/drawingml/2006/picture"

      IMAGE_REL_TYPE = Ooxml::PartRegistry.find_by_key(:image).rel_type
      Ractor.make_shareable(IMAGE_REL_TYPE)

      # Content type per image file extension.
      IMAGE_CONTENT_TYPES = {
        ".png" => "image/png",
        ".jpg" => "image/jpeg",
        ".jpeg" => "image/jpeg",
        ".gif" => "image/gif",
        ".bmp" => "image/bmp",
        ".tiff" => "image/tiff",
        ".tif" => "image/tiff",
        ".svg" => "image/svg+xml",
      }.freeze

      PNG_MAGIC = "\x89PNG".b
      Ractor.make_shareable(PNG_MAGIC)
      JPEG_MAGIC = "\xFF\xD8".b
      Ractor.make_shareable(JPEG_MAGIC)

      # JPEG SOF markers that carry the frame dimensions.
      JPEG_SOF_MARKERS = [
        0xC0,
        0xC1,
        0xC2,
        0xC3,
        0xC5,
        0xC6,
        0xC7,
        0xC9,
        0xCA,
        0xCB,
        0xCD,
        0xCE,
        0xCF,
      ].freeze

      # Register an image part on the document for DOCX packaging.
      #
      # @param document [DocumentBuilder, DocumentRoot] Target document
      # @param path [String] Path to image file
      # @return [String] Relationship ID (e.g., 'rId5')
      def self.register_image(document, path)
        root = document_root(document)
        alloc = allocator_for(document, root)
        target = "media/#{File.basename(path)}"
        r_id = relationship_id_for(alloc, target, path)

        store_image_part(root, r_id, target, path) if root
        r_id
      end

      def self.document_root(document)
        document.is_a?(Uniword::Builder::DocumentBuilder) ? document.model : document
      end
      private_class_method :document_root

      def self.allocator_for(document, root)
        if document.is_a?(Uniword::Builder::DocumentBuilder)
          document.allocator
        elsif root
          root.allocator ||= Docx::IdAllocator.new
        end
      end
      private_class_method :allocator_for

      def self.relationship_id_for(alloc, target, path)
        if alloc
          alloc.alloc_rid(target: target, type: IMAGE_REL_TYPE)
        else
          "rId#{deterministic_id('img_rid', path)}"
        end
      end
      private_class_method :relationship_id_for

      def self.image_content_type(path)
        ext = File.extname(path).downcase
        IMAGE_CONTENT_TYPES.fetch(ext, "application/octet-stream")
      end
      private_class_method :image_content_type

      def self.store_image_part(root, r_id, target, path)
        root.image_parts[r_id] = Docx::ImagePart.new(
          r_id: r_id,
          data: File.binread(path),
          content_type: image_content_type(path),
          target: target,
          source_path: path,
        )
      end
      private_class_method :store_image_part

      # Read image dimensions from file (PNG/JPEG/GIF)
      #
      # @param path [String] Path to image file
      # @return [Array(Integer, Integer)] [width, height] in pixels
      def self.read_dimensions(path)
        data = File.binread(path)[0..64]
        return png_dimensions(data) if data&.start_with?(PNG_MAGIC)
        return jpeg_dimensions(path) if data&.start_with?(JPEG_MAGIC)

        [100, 100]
      rescue StandardError => e
        log_dimension_failure(e)
        [100, 100]
      end

      def self.log_dimension_failure(error)
        Uniword.logger&.debug do
          "Image dimension detection failed: #{error.message}"
        end
      end
      private_class_method :log_dimension_failure

      # PNG: width at offset 16, height at offset 20 (big-endian uint32)
      def self.png_dimensions(data)
        w = data[16, 4].unpack1("N")
        h = data[20, 4].unpack1("N")
        [w, h]
      end
      private_class_method :png_dimensions

      def self.jpeg_dimensions(path)
        io = StringIO.new(File.binread(path))
        io.read(2) # SOI
        jpeg_dimensions_from(io) || [100, 100]
      end
      private_class_method :jpeg_dimensions

      def self.jpeg_dimensions_from(io)
        loop do
          marker = io.read(2)
          break unless marker&.start_with?("\xFF".b)

          length = io.read(2)&.unpack1("n")
          break unless length

          payload = io.read(length - 2)
          dimensions = jpeg_sof_dimensions(payload, marker.bytes[1])
          return dimensions if dimensions
        end
        nil
      end
      private_class_method :jpeg_dimensions_from

      def self.jpeg_sof_dimensions(payload, byte1)
        return unless JPEG_SOF_MARKERS.include?(byte1)

        h = payload[0, 2].unpack1("n")
        w = payload[2, 2].unpack1("n")
        [w, h]
      end
      private_class_method :jpeg_sof_dimensions

      # Create an inline Drawing from an image file
      #
      # Builds the full OOXML Picture chain:
      #   Drawing > Inline > Graphic > GraphicData > Picture
      #     > nvPicPr > cNvPr + cNvPicPr
      #     > blipFill > blip(r:embed) + stretch > fillRect
      #     > spPr > xfrm(off+ext) + prstGeom
      #
      # @param document [DocumentBuilder, DocumentRoot] Target document
      # @param path [String] Path to image file
      # @param width [Integer, nil] Width in EMU (914400 EMU = 1 inch)
      # @param height [Integer, nil] Height in EMU
      # @param alt_text [String, nil] Alternative text
      # @return [Wordprocessingml::Drawing]
      def self.create_drawing(document, path, width: nil, height: nil,
                              alt_text: nil)
        r_id = register_image(document, path)
        w, h = resolve_dimensions(path, width, height)
        drawing = Wordprocessingml::Drawing.new
        drawing.inline = build_inline(r_id, path, w, h, alt_text)
        drawing
      end

      def self.resolve_dimensions(path, width, height)
        px_w, px_h = read_dimensions(path)
        [width || (px_w * 9525), height || (px_h * 9525)] # pixels to EMU
      end
      private_class_method :resolve_dimensions

      def self.build_inline(r_id, path, width, height, alt_text)
        inline = WpDrawing::Inline.new(dist_t: 0, dist_b: 0, dist_l: 0,
                                       dist_r: 0)
        inline.extent = WpDrawing::Extent.new(cx: width, cy: height)
        inline.effect_extent = WpDrawing::EffectExtent.new(l: 0, t: 0, r: 0,
                                                           b: 0)
        inline.doc_properties = doc_properties("inline", path, alt_text)
        inline.graphic = build_graphic(r_id, width, height)
        inline
      end
      private_class_method :build_inline

      def self.doc_properties(kind, path, alt_text)
        WpDrawing::DocProperties.new(
          id: deterministic_id(kind, path),
          name: File.basename(path, ".*"),
          descr: alt_text,
        )
      end
      private_class_method :doc_properties

      # Create a floating (anchored) Drawing from an image file
      #
      # @param document [DocumentBuilder, DocumentRoot] Target document
      # @param path [String] Path to image file
      # @param width [Integer, nil] Width in EMU
      # @param height [Integer, nil] Height in EMU
      # @param alt_text [String, nil] Alternative text
      # @param align [Symbol, nil] Horizontal alignment (:left, :center, :right)
      # @param vertical_align [Symbol, nil] Vertical alignment (:top, :middle, :bottom)
      # @param wrap [Symbol] Text wrapping (:square, :none, :top_and_bottom, default :square)
      # @param behind_text [Boolean] Place image behind text (default false)
      # @param pos_x [Integer, nil] Horizontal position offset in EMU
      # @param pos_y [Integer, nil] Vertical position offset in EMU
      # @return [Wordprocessingml::Drawing]
      def self.create_floating(document, path, width: nil, height: nil, alt_text: nil,
                               align: nil, vertical_align: nil, wrap: :square,
                               behind_text: false, pos_x: nil, pos_y: nil)
        r_id = register_image(document, path)
        size = resolve_dimensions(path, width, height)
        anchor_opts = { align: align, vertical_align: vertical_align,
                        wrap: wrap, behind_text: behind_text, pos_x: pos_x,
                        pos_y: pos_y }
        drawing = Wordprocessingml::Drawing.new
        drawing.anchor = build_anchor(r_id, path, size, alt_text, anchor_opts)
        drawing
      end

      def self.build_anchor(r_id, path, size, alt_text, opts)
        anchor = WpDrawing::Anchor.new
        configure_anchor_frame(anchor, opts[:behind_text])
        anchor.position_h = horizontal_position(opts)
        anchor.position_v = vertical_position(opts)
        apply_text_wrap(anchor, opts[:wrap])
        configure_anchor_geometry(anchor, r_id, path, size, alt_text)
        anchor
      end
      private_class_method :build_anchor

      def self.configure_anchor_frame(anchor, behind_text)
        anchor.simple_pos = WpDrawing::SimplePos.new(x: 0, y: 0)
        anchor.relative_height = 251_658_240
        anchor.behind_doc = behind_text ? "1" : "0"
        anchor.locked = "0"
        anchor.layout_in_cell = "1"
        anchor.allow_overlap = "1"
      end
      private_class_method :configure_anchor_frame

      def self.horizontal_position(opts)
        position = WpDrawing::PositionH.new(relative_from: "margin")
        if opts[:align]
          position.align = opts[:align].to_s
        elsif opts[:pos_x]
          position.pos_offset = opts[:pos_x]
        else
          position.align = "left"
        end
        position
      end
      private_class_method :horizontal_position

      def self.vertical_position(opts)
        position = WpDrawing::PositionV.new(relative_from: "margin")
        if opts[:vertical_align]
          position.align = opts[:vertical_align].to_s
        elsif opts[:pos_y]
          position.pos_offset = opts[:pos_y]
        else
          position.align = "top"
        end
        position
      end
      private_class_method :vertical_position

      def self.apply_text_wrap(anchor, wrap)
        case wrap
        when :none
          anchor.wrap_none = WpDrawing::WrapNone.new
        when :square
          anchor.wrap_square = WpDrawing::WrapSquare.new(wrap_text: "bothSides")
        when :top_and_bottom
          anchor.wrap_top_and_bottom = WpDrawing::WrapTopAndBottom.new
        end
      end
      private_class_method :apply_text_wrap

      def self.configure_anchor_geometry(anchor, r_id, path, size, alt_text)
        anchor.extent = WpDrawing::Extent.new(cx: size[0], cy: size[1])
        anchor.effect_extent = WpDrawing::EffectExtent.new
        anchor.doc_properties = doc_properties("anchor", path, alt_text)
        anchor.graphic = build_graphic(r_id, size[0], size[1])
      end
      private_class_method :configure_anchor_geometry

      # Create a Run containing an inline image Drawing
      #
      # @param document [DocumentBuilder, DocumentRoot] Target document
      # @param path [String] Path to image file
      # @param width [Integer, nil] Width in EMU
      # @param height [Integer, nil] Height in EMU
      # @param alt_text [String, nil] Alternative text
      # @return [Wordprocessingml::Run]
      def self.create_run(document, path, width: nil, height: nil,
alt_text: nil)
        run = Wordprocessingml::Run.new
        run.drawings << create_drawing(document, path,
                                       width: width, height: height,
                                       alt_text: alt_text)
        run
      end

      # Create a Run containing a floating image Drawing
      #
      # @param document [DocumentBuilder, DocumentRoot] Target document
      # @param path [String] Path to image file
      # @param width [Integer, nil] Width in EMU
      # @param height [Integer, nil] Height in EMU
      # @param alt_text [String, nil] Alternative text
      # @param align [Symbol, nil] Horizontal alignment
      # @param vertical_align [Symbol, nil] Vertical alignment
      # @param wrap [Symbol] Text wrapping style
      # @param behind_text [Boolean] Place behind text
      # @return [Wordprocessingml::Run]
      def self.create_floating_run(document, path, width: nil, height: nil,
                                   alt_text: nil, align: nil,
                                   vertical_align: nil, wrap: :square,
                                   behind_text: false)
        run = Wordprocessingml::Run.new
        run.drawings << create_floating(document, path,
                                        width: width, height: height,
                                        alt_text: alt_text, align: align,
                                        vertical_align: vertical_align,
                                        wrap: wrap, behind_text: behind_text)
        run
      end

      class << self
        include DeterministicId

        # Build the Graphic > GraphicData > Picture chain
        #
        # @param r_id [String] Relationship ID for the image
        # @param width [Integer] Width in EMU
        # @param height [Integer] Height in EMU
        # @return [Drawingml::Graphic]
        def build_graphic(r_id, width, height)
          graphic_data = Drawingml::GraphicData.new(uri: PIC_URI)
          graphic_data.picture = build_picture(r_id, width, height)

          graphic = Drawingml::Graphic.new
          graphic.graphic_data = graphic_data
          graphic
        end

        # Build the Picture::Picture element
        #
        # @param r_id [String] Relationship ID for the image
        # @param width [Integer] Width in EMU
        # @param height [Integer] Height in EMU
        # @return [Picture::Picture]
        def build_picture(r_id, width, height)
          pic = Picture::Picture.new
          pic.nv_pic_pr = picture_nv_pr(r_id)
          pic.blip_fill = picture_blip_fill(r_id)
          pic.sp_pr = picture_shape_properties(width, height)
          pic
        end

        private

        def picture_nv_pr(r_id)
          nv_pr = Picture::NonVisualPictureProperties.new
          nv_pr.c_nv_pr = Picture::NonVisualDrawingProperties.new(
            id: deterministic_id("pic", r_id),
            name: "Picture",
          )
          nv_pr.c_nv_pic_pr = Picture::NonVisualPictureDrawingProperties.new
          nv_pr
        end

        def picture_blip_fill(r_id)
          blip_fill = Picture::PictureBlipFill.new
          blip_fill.blip = Drawingml::Blip.new(embed: r_id)
          blip_fill.stretch = Picture::PictureStretch.new
          blip_fill.stretch.fill_rect = Picture::FillRect.new
          blip_fill
        end

        def picture_shape_properties(width, height)
          sp_pr = Picture::PictureShapeProperties.new
          sp_pr.xfrm = picture_transform(width, height)
          sp_pr.prst_geom = picture_preset_geometry
          sp_pr
        end

        def picture_transform(width, height)
          xfrm = Drawingml::Transform2D.new
          xfrm.off = Drawingml::Offset.new(x: 0, y: 0)
          xfrm.ext = Drawingml::Extents.new(cx: width, cy: height)
          xfrm
        end

        def picture_preset_geometry
          geom = Drawingml::PresetGeometry.new(prst: "rect")
          geom.av_lst = Drawingml::AdjustValueList.new
          geom
        end
      end
    end
  end
end
