module HrLite
  # Slip PDF entry point. Host override first (earthly_vms plugs its cached
  # WickedPdf service in via config.render_pdf); otherwise a built-in
  # WickedPdf render when the gem is present; otherwise nil — the controller
  # explains that PDF is not configured rather than crashing.
  module PdfRenderer
    # No cache_key (a preview of something unsaved): rendered fresh by the
    # built-in renderer when there is one, because a host that caches by key
    # would file every such render under the same entry.
    # `options` are wkhtmltopdf's (the certificate is landscape); a host hook is
    # passed them only when there are any, so a slip-only hook needs no change.
    def self.render(template:, assigns:, cache_key: nil, options: {})
      if HrLite.config.render_pdf && (cache_key || !wicked_pdf_class)
        HrLite.config.render_pdf.call(template: template, assigns: assigns, cache_key: cache_key, **(options.any? ? { options: options } : {}))
      elsif wicked_pdf_class
        wicked_pdf_class.new.pdf_from_string(html(template: template, assigns: assigns), page_size: "A4", **options)
      end
    end

    # The page the PDF is printed from; previews show the same page.
    def self.html(template:, assigns:)
      HrLite::ApplicationController.render(template: template, assigns: assigns, layout: "hr_lite/pdf", formats: [ :html ])
    end

    # Seam for tests and for hosts that lazy-load wicked_pdf.
    def self.wicked_pdf_class
      defined?(WickedPdf) ? WickedPdf : nil
    end
  end
end
