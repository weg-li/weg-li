require("select2")(window, window.jQuery);
require("jquery-zoom");

$(document).ready(() => {
  $('[data-toggle="popover"]').popover();
  $('[data-toggle="tooltip"]').tooltip();
});

$(document).ready(() => {
  $(".zoom").zoom();
});

$(document).ready(() => {
  $("select.tag-input").select2({
    theme: "bootstrap",
    tags: true,
    tokenSeparators: [","],
    width: "100%",
    createTag: (params) => {
      const term = $.trim(params.term);
      if (term === "") return null;
      return { id: term, text: term, newTag: true };
    },
  });
  $('select[data-select2-disabled!="true"]:not(.tag-input)').select2({ theme: "bootstrap" });
});

$(document).ready(() => {
  $(".carousel").carousel();
});

$(document).on("shown.bs.dropdown", (event) => {
  $(event.relatedTarget).siblings().find("form").find("input[autofocus]").focus();
});
