require "open3"
require "stringio"

class PtmContingencyPhoto
  class InvalidUpload < StandardError; end

  def self.prepare(upload)
    unless upload.is_a?(ActionDispatch::Http::UploadedFile) && upload.size <= PtmContingencyReport::PHOTO_UPLOAD_LIMIT &&
        PtmContingencyReport::PHOTO_TYPES.include?(Marcel::MimeType.for(upload.tempfile))
      raise InvalidUpload, "deben ser JPG, PNG o WebP de hasta 10 MB cada una"
    end

    upload.rewind
    output = resize(upload.tempfile, max_edge: 1280)
    filename = ActiveStorage::Filename.new(upload.original_filename).base
    { io: StringIO.new(output), filename: "#{filename}.jpg", content_type: "image/jpeg", identify: false }
  rescue SystemCallError => error
    Rails.logger.error("PTM contingency photo processor unavailable: #{error.class}")
    raise InvalidUpload, "no se pudieron preparar en este momento. Intenta subirlas nuevamente"
  end

  def self.preview(photo)
    return if photo.byte_size > PtmContingencyReport::PHOTO_UPLOAD_LIMIT ||
      !PtmContingencyReport::PHOTO_TYPES.include?(photo.content_type)

    resize(photo.download, max_edge: 640)
  rescue StandardError => error
    Rails.logger.warn("PTM contingency photo preview failed: #{error.class}")
    nil
  end

  def self.resize(input, max_edge:)
    output, _stderr, status = Open3.capture3(
      ENV.to_h.slice("PATH", "LANG"),
      "node", Rails.root.join("script/resize_contingency_photo.cjs").to_s, max_edge.to_s,
      stdin_data: input, binmode: true, unsetenv_others: true
    )
    return output if status.success? && output.start_with?("\xff\xd8".b)

    raise InvalidUpload, "no se pudieron reducir. Revisa que el archivo se pueda abrir o elige una versión más pequeña"
  end
  private_class_method :resize
end
