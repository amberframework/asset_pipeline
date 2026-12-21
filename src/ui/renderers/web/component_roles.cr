# Web presentation of the same optional roles used by the Apple visitors.
class UI::Web::Renderer
  private def component_css : String
    colors = @design_tokens.component_palette
    return "" unless colors
    String.build do |css|
      [false, true].each do |dark|
        css << "@media(prefers-color-scheme:dark){" if dark
        css << ":root{"
        colors.each do |name, pair|
          css << "--ap-ui-" << name << ":#" << (dark ? pair.last : pair.first) << ";"
        end
        css << "}"
        css << "}" if dark
      end
      # An explicit appearance (`data-ap-theme` on the root, as the token
      # rules already read) wins over the system's.
      {"light", "dark"}.each_with_index do |scheme, index|
        css << ":root[data-ap-theme=" << scheme << "]{"
        colors.each do |name, pair|
          css << "--ap-ui-" << name << ":#" << (index == 0 ? pair.first : pair.last) << ";"
        end
        css << "}"
      end
      css << <<-CSS
        @font-face{font-family:Interface;src:url('#{@design_tokens.type.family_sans}-Variable.woff2');font-weight:200 900}
        @font-face{font-family:Display;src:url('#{@design_tokens.type.family_display}-Variable.woff2');font-weight:200 900}
        @font-face{font-family:Display;src:url('#{@design_tokens.type.family_display}-Italic.woff2');font-style:italic;font-weight:200 900}
        body{margin:0;font:600 14px Interface,sans-serif;background:var(--ap-ui-canvas);color:var(--ap-ui-ink)}
        [data-ap-view],[data-ap-view] *{box-sizing:border-box;min-width:0}
        .am-split-view{min-height:100vh}
        .am-split-view__sidebar,[data-ap-role=Sidebar]{background:var(--ap-ui-sidebar)}
        [data-ap-role=Sidebar]{padding:24px 16px;min-height:100vh}
        [data-ap-role=Sidebar]>:first-child{text-align:center}
        .am-split-view>div:nth-child(2),[data-ap-role=Content]:not([data-ap-view=ScrollView]){padding:24px 32px}
        [data-ap-view=Label]{color:var(--ap-ui-ink)!important;font-family:Interface,sans-serif!important;overflow-wrap:anywhere}
        [data-ap-role=Display],[data-ap-role=Brand],[data-ap-role=Title],[data-ap-role=Heading]{font:700 26px Display,serif!important}
        [data-ap-role=Display]{font-size:36px!important;letter-spacing:-.03em}
        [data-ap-role=Subtitle],[data-ap-role=Identifier]{font:450 13px Interface,sans-serif!important;color:var(--ap-ui-muted)!important}
        [data-ap-role=Eyebrow],[data-ap-role=Accent],[data-ap-emphasis]{color:var(--ap-ui-link)!important}
        [data-ap-emphasis]{font-style:italic}
        [data-ap-role=Eyebrow]{font-size:11px!important;letter-spacing:.1em}
        [data-ap-view=Card]{border:1px solid var(--ap-ui-border);padding:16px;border-radius:14px;position:relative;background:var(--ap-ui-card);box-shadow:0 5px 12px color-mix(in srgb,var(--ap-ui-shadow) 9%,transparent)}
        [data-ap-role=Sheet]{padding:32px;background:var(--ap-ui-sheet);min-height:calc(100vh - 48px)}
        [data-ap-folded]::after{content:'';position:absolute;top:0;right:0;width:22px;height:22px;border:solid var(--ap-ui-crease);border-width:0 0 1px 1px;border-radius:0 0 0 6px;background:linear-gradient(45deg,var(--ap-ui-flap) 48%,var(--ap-ui-crease) 50%,transparent 52%);pointer-events:none}
        [data-ap-role=Portrait],[data-ap-role=Detail]{height:143px;width:100%;border-radius:10px;object-fit:fill!important}
        [data-ap-role=Detail]{height:228px}
        [data-ap-role=Emblem]{height:36px}
        [data-ap-role=LargeEmblem]{height:48px}
        button[data-ap-view]{padding:8px 14px;display:inline-flex;align-items:center;gap:8px;justify-content:center;background:var(--ap-ui-second);border:1px solid var(--ap-ui-secondLine);border-radius:10px;color:var(--ap-ui-ink);font:700 14px Interface,sans-serif}
        button[data-ap-style=Prominent]{background:linear-gradient(var(--ap-ui-primary),var(--ap-ui-primaryEnd));color:var(--ap-ui-terminal)}
        button[data-ap-style=Borderless]{background:transparent;border:0;color:var(--ap-ui-link)}
        button[data-ap-role=Selected],button[data-ap-role=Status]{background:var(--ap-ui-amber);color:var(--ap-ui-waiting)}
        button[data-ap-role=PositiveStatus]{background:var(--ap-ui-green);color:var(--ap-ui-adopted)}
        [data-ap-view] input,[data-ap-view] [contenteditable]{background:var(--ap-ui-field)!important;color:var(--ap-ui-ink)!important;border:1px solid var(--ap-ui-fieldLine)!important;border-radius:10px;padding:12px;accent-color:var(--ap-ui-accent)}
        [data-ap-view] svg{vertical-align:middle;margin-right:4px}
        [data-ap-view=Grid]>div>*{height:100%}
        [data-ap-view=Grid]{align-items:stretch}
        [data-ap-view=Spacer]{flex:1}
        [data-ap-view=Divider]{background:var(--ap-ui-line)!important}
        [data-ap-equal] > *{flex:1 1 0}
        [data-ap-view=IconButton] svg{margin:0;color:var(--ap-ui-link)}
        [data-ap-role=Profile]{align-self:stretch;padding:12px}
        [data-ap-role=Profile] [data-ap-view=Avatar]{background:var(--ap-ui-amber)!important;color:var(--ap-ui-link)!important}
        .am-split-view__sidebar{flex-shrink:0}
        [data-ap-view=Card][data-ap-role=SignIn]{margin:auto;padding:0;width:min(760px,95vw)}
        body:has(>[data-ap-role=SignIn]){display:grid;min-height:100vh}
        [data-ap-role=SignIn]>[data-ap-equal]{align-items:stretch!important}
        [data-ap-role=Hero]{padding:32px;background:var(--ap-ui-sidebar)}
        [data-ap-role=Hero] [data-ap-role=Profile]{margin-top:64px}
        [data-ap-role=Summary]{box-shadow:none}
        [data-ap-role=Summary] [data-ap-view=Label]{font-size:14px!important;white-space:nowrap}
        [data-ap-role=Summary] [data-ap-view=Label]:last-child{font:700 22px Display,serif!important}
        [data-ap-role=Summary] [data-ap-role=Status]{color:var(--ap-ui-link)!important}
        [data-ap-role=Summary] [data-ap-role=PositiveStatus]{color:var(--ap-ui-adopted)!important}
        [data-ap-role=Sidebar] button{justify-content:flex-start;font-size:14px}
        [data-ap-role=Sidebar] [data-ap-role=Accent]{font-size:12px!important;margin-bottom:16px}
        [data-ap-role=Content]>[data-ap-view=VStack]:has(>[data-ap-view=Spacer]){min-height:calc(100vh - 118px)}
        [data-ap-role=Panel]{box-shadow:none;background:var(--ap-ui-panel)}
        [data-ap-role=Empty]{border-style:dashed;display:grid;min-height:48vh;padding:40px}
        [data-ap-role=Empty] [data-ap-role=Subtitle]{max-width:42ch}
        [data-ap-role=Empty] [data-ap-role=Emblem]{background:var(--ap-ui-amber);color:var(--ap-ui-link)!important;border-radius:10px;padding:10px}
        [data-ap-role=Toolbar]{margin-top:16px;padding-top:12px;border-top:1px solid var(--ap-ui-line)}
        [data-ap-role=Caption],[data-ap-role=Accent]{font-size:13px!important}
        [data-ap-role=Warning],[data-ap-role=Success]{padding:12px 16px;border-radius:10px;background:var(--ap-ui-warning);color:var(--ap-ui-error)!important}
        [data-ap-role=Success]{background:var(--ap-ui-green)}
        [data-ap-role=Success] [data-ap-view=Label]{color:var(--ap-ui-adopted)!important;font-size:13px!important}
        [data-ap-role=Selected][data-ap-view=Card]{border-color:var(--ap-ui-accent)}
        button[data-ap-role=Status],button[data-ap-role=PositiveStatus]{border-radius:99px;font-size:11px;white-space:nowrap;min-height:24px!important;padding:3px 10px}
        button[data-ap-role=Status]::before,button[data-ap-role=PositiveStatus]::before{content:'●';font-size:9px}
        [data-ap-view=SegmentedControl]{border:1px solid var(--ap-ui-fieldLine)!important;background:var(--ap-ui-track);border-radius:10px!important;padding:3px}
        [data-ap-view=SegmentedControl]>div{display:grid;place-items:center;flex:auto;padding:6px 13px!important;border:1px solid transparent!important;min-height:32px!important;font-size:13px!important;color:var(--ap-ui-soft)!important;background:transparent!important}
        [data-ap-view=SegmentedControl]>[aria-pressed=true]{color:var(--ap-ui-link)!important;background:var(--ap-ui-selected)!important;border-color:var(--ap-ui-strong)!important;border-radius:8px}
        [data-ap-view] input:not([type=checkbox]):not([type=range]){flex:auto;padding:10px 14px;font:500 14px Interface,sans-serif;border-radius:10px!important}
        [data-ap-view] input:focus,[data-ap-view] [contenteditable]:focus{outline:2px solid var(--ap-ui-accent)}
        [data-ap-view=Toggle] input[type=checkbox]{min-width:46px!important;min-height:26px!important;height:26px!important;padding:3px;background:var(--ap-ui-off)!important}
        [data-ap-view=Toggle] input:checked{background:var(--ap-ui-on)!important}
        [data-ap-view=Toggle] input::after{content:'';display:block;width:18px;height:18px;border-radius:50%;background:var(--ap-ui-idleThumb)}
        [data-ap-view=Toggle] input:checked::after{background:var(--ap-ui-thumb);transform:translateX(20px)}
        [data-ap-view=TextArea] [contenteditable]{min-height:136px;font:500 14px Interface,sans-serif;padding:14px!important;border-radius:10px!important}
        [data-ap-view=Stepper]{background:var(--ap-ui-field);border:1px solid var(--ap-ui-fieldLine);border-radius:10px;overflow:hidden;justify-content:space-between}
        [data-ap-view=Stepper] button{background:var(--ap-ui-second);color:var(--ap-ui-ink);border-color:var(--ap-ui-line)!important}
        [data-ap-error]{display:grid;gap:4px;color:var(--ap-ui-error);font-size:13px}
        [data-ap-error] input[aria-invalid=true]{border-color:var(--ap-ui-error)!important}
        [data-ap-role=Panel]:has([data-ap-role=Caption]) [data-ap-view=Stepper]>span:first-child,
        [data-ap-view=VStack]:has(>[data-ap-view=HStack]>[data-ap-role=Caption])>[data-ap-view=Stepper]>span:first-child,
        [data-ap-view=VStack]:has(>[data-ap-view=HStack]>[data-ap-role=Caption])>[data-ap-view=Slider]>span:first-child,
        [data-ap-role=Panel]:has([data-ap-role=Caption]) [data-ap-view=Slider]>span:first-child{position:absolute;clip-path:inset(50%);width:1px;height:1px;overflow:hidden}
        [data-ap-legend]{display:flex;justify-content:space-between;flex-basis:100%;font-size:11px;color:var(--ap-ui-muted);padding:4px}
        [data-ap-view=Slider]{flex-wrap:wrap;row-gap:2px!important}
        [data-ap-view=Slider] input{flex:auto;accent-color:var(--ap-ui-accent)}
        [data-ap-knob=crystal] input{-webkit-appearance:none;appearance:none;border:none!important;background:transparent!important}
        [data-ap-knob=crystal] input::-webkit-slider-runnable-track{height:6px;background:var(--ap-ui-rail);border-radius:6px}
        [data-ap-knob=crystal] input::-webkit-slider-thumb{-webkit-appearance:none;width:26px;height:26px;margin-top:-10px;background:url(knob.svg) center/contain no-repeat}
        [data-ap-view=Sheet]{max-height:none!important}
        [data-ap-view=ConfirmationDialog]{backdrop-filter:blur(3px)}
        @media(prefers-color-scheme:dark){[data-ap-view=Image]{content:var(--ap-dark-source,normal)}}
        :root[data-ap-theme=dark] [data-ap-view=Image]{content:var(--ap-dark-source,normal)}
        :root[data-ap-theme=light] [data-ap-view=Image]{content:normal}
        [data-ap-view=ConfirmationDialog]>div{position:relative;background:var(--ap-ui-card)!important;border-radius:16px!important;border:1px solid var(--ap-ui-border);width:min(420px,94vw);max-width:94vw!important}
        [data-ap-view=ConfirmationDialog]>div>span{text-align:left!important;color:var(--ap-ui-ink)!important}
        [data-ap-view=ConfirmationDialog]>div>span:first-child{font:700 22px Display,serif!important;display:flow-root!important;margin-bottom:16px!important}
        [data-ap-view=ConfirmationDialog]>div>span>svg{float:left;padding:12px;width:40px;height:40px;margin-right:14px;border-radius:10px;color:var(--ap-ui-error);background:var(--ap-ui-warning)}
        [data-ap-view=ConfirmationDialog]>div>span>span{display:block;color:var(--ap-ui-muted);font:600 12px monospace}
        [data-ap-view=ConfirmationDialog]>div>div{border-top:1px solid var(--ap-ui-line);padding-top:16px;justify-content:flex-end!important;flex-wrap:wrap}
        [data-ap-view=ConfirmationDialog] button{color:var(--ap-ui-ink);border-radius:10px!important}
        button[data-ap-destructive]{background:linear-gradient(var(--ap-ui-danger),var(--ap-ui-dangerEnd))!important;color:var(--ap-ui-white)!important}
        [data-ap-view=Skeleton]{background:var(--ap-ui-skeleton)!important;width:84px!important}
        [data-ap-view=Skeleton][data-shape=block]{height:36px!important;width:136px!important}
        [data-ap-view=Skeleton][data-ap-role=Portrait]{height:150px!important;width:100%!important}
        [data-ap-view=Skeleton][data-ap-role=Heading]{height:24px!important;width:45%!important}
        [data-ap-view=Skeleton][data-ap-role=Compact]{width:24px!important}
        @media(min-width:901px){
          .am-split-view[data-ap-role=Navigation]{flex-direction:column;background:var(--ap-ui-canvas)}
          html:has(.am-split-view[data-ap-role=Navigation]){scrollbar-gutter:auto}
          [data-ap-role=Navigation]>.am-split-view__sidebar{width:100%!important;border-right:0!important;border-bottom:1px solid var(--ap-ui-line)}
          [data-ap-role=Navigation] [data-ap-role=Sidebar]{min-height:0;flex-direction:row!important;align-items:center!important;padding:10px 32px}
          [data-ap-role=Navigation] [data-ap-role=Sidebar]>:first-child{flex-direction:row!important;margin-right:auto;gap:12px!important}
          [data-ap-role=Navigation] [data-ap-role=Sidebar] :is([data-ap-role=Profile],[data-ap-role=Accent],[data-ap-view=Divider],[data-ap-view=Spacer]){display:none!important}
          [data-ap-role=Navigation] [data-ap-role=Sheet]{min-height:0;max-width:1180px;margin:0 auto}
          [data-ap-role=Navigation] [data-ap-role=Content]>[data-ap-view=VStack]:has(>[data-ap-view=Spacer]){min-height:0}
          [data-ap-role=Navigation] [data-ap-role=Empty]{flex:auto}
        }
        @media(max-width:900px){[data-ap-view=Grid]{grid-template-columns:1fr!important}.am-split-view__sidebar{display:none}}
      CSS
    end
  end

  private def append_symbol(element : Components::Elements::ContainerElement, symbol : String) : Nil
    return unless @design_tokens.component_palette && symbol.matches?(/\A[a-z0-9-]+\z/)
    element.add_raw_html(%(<svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24"><use href="ap-icons.svg#ap-icon-#{symbol}"/></svg>))
  end
end
