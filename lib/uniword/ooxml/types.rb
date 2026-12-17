# frozen_string_literal: true

module Uniword
  module Ooxml
    # Type classes for OOXML elements with namespace declarations
    #
    # This module contains Type::Value classes that declare their namespaces
    # following the lutaml-model pattern. Types provide namespace information
    # that propagates to serialization automatically.
    #
    # @see https://github.com/lutaml/lutaml-model/blob/main/TODO.value-namespace.md
    module Types
      # Dublin Core Types (dc: namespace)
      autoload :DcTitleType, "#{__dir__}/types/dc_title_type"
      autoload :DcSubjectType, "#{__dir__}/types/dc_subject_type"
      autoload :DcCreatorType, "#{__dir__}/types/dc_creator_type"
      autoload :DcDescriptionType, "#{__dir__}/types/cp_description_type" # File is cp_*, class is Dc*

      # Core Properties Types (cp: namespace)
      autoload :CpKeywordsType, "#{__dir__}/types/cp_keywords_type"
      autoload :CpDescriptionType, "#{__dir__}/types/cp_description_type"
      autoload :CpLastModifiedByType,
               "#{__dir__}/types/cp_last_modified_by_type"
      autoload :CpRevisionType, "#{__dir__}/types/cp_revision_type"

      # Dublin Core Terms Types (dcterms: namespace)
      autoload :DctermsW3cdtfType, "#{__dir__}/types/dcterms_w3cdtf_type"
      autoload :DctermsCreatedType, "#{__dir__}/types/dcterms_created_type"
      autoload :DctermsModifiedType, "#{__dir__}/types/dcterms_modified_type"

      # XML namespace types (xml: namespace) - use built-in :xml_space type via Lutaml::Xml::W3c::XmlSpaceType

      # Markup Compatibility types (mc: namespace)
      autoload :McIgnorable, "#{__dir__}/types/mc_ignorable_type"

      # OOXML boolean type (for 1/0 boolean encoding)
      autoload :OoxmlBoolean, "#{__dir__}/types/ooxml_boolean"

      # OOXML boolean type for optional attributes (nil-omitting)
      # Serializes true -> "1", false/nil -> omitted
      autoload :OoxmlBooleanOptional, "#{__dir__}/types/ooxml_boolean_optional"

      # ST_HexColor constrained string type ("auto" or 6 hex digits)
      autoload :HexColorValue, "#{__dir__}/types/hex_color_value"

      # ST_ThemeColor enumeration carrier type
      autoload :ThemeColorValue, "#{__dir__}/types/theme_color_value"

      # ST_UnsignedDecimalNumber constrained integer type (non-negative)
      autoload :UnsignedDecimalNumber,
               "#{__dir__}/types/unsigned_decimal_number"

      # Relationships namespace type for r:embed/r:link cross-namespace attrs
      autoload :RelationshipId, "#{__dir__}/types/relationship_id"

      # WordProcessingML namespace type for qualified w:val attributes
      autoload :WmlVal, "#{__dir__}/types/wml_val"

      # WordProcessingML namespace type for qualified integer attributes
      autoload :WmlInt, "#{__dir__}/types/wml_int"

      # schemaLibrary namespace type for sl: qualified attributes
      autoload :SchemaLibraryVal, "#{__dir__}/types/schema_library_val"

      # Additional Characteristics namespace type
      autoload :CharacteristicsVal, "#{__dir__}/types/characteristics_val"

      # Variant Types (vt: namespace) for OLE property values
      autoload :VariantTypes, "#{__dir__}/types/variant_types"

      # Variant type class names keyed by element name
      VT_CLASS_NAMES = {
        "lpwstr" => "VtLpwstr",
        "lpstr" => "VtLpstr",
        "bstr" => "VtBstr",
        "i1" => "VtI1",
        "i2" => "VtI2",
        "i4" => "VtI4",
        "i8" => "VtI8",
        "int" => "VtInt",
        "ui1" => "VtUi1",
        "ui2" => "VtUi2",
        "ui4" => "VtUi4",
        "ui8" => "VtUi8",
        "uint" => "VtUint",
        "r4" => "VtR4",
        "r8" => "VtR8",
        "decimal" => "VtDecimal",
        "bool" => "VtBool",
        "date" => "VtDate",
        "filetime" => "VtFiletime",
        "cy" => "VtCy",
        "error" => "VtError",
        "clsid" => "VtClsid",
        "empty" => "VtEmpty",
        "null" => "VtNull",
      }.freeze

      # Convenience aliases for commonly used variant types
      def self.vt_class_for(element_name)
        class_name = VT_CLASS_NAMES[element_name]
        VariantTypes.const_get(class_name) if class_name
      end
    end
  end
end
