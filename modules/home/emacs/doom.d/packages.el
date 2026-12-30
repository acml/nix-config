;; -*- no-byte-compile: t; -*-
;;; $DOOMDIR/packages.el

(package! shell-maker)
(package! acp)
(package! agent-shell)

(package! eca :built-in 'prefer)

(package! ascii :recipe (:host github :repo "acml/ascii"))
(package! beginend)
(package! breadcrumb)
(package! catppuccin-theme)
(package! daemons)
(package! dired-auto-readme :recipe (:host github :repo "amno1/dired-auto-readme"))
(package! disk-usage)
(package! dts-mode)
(package! dwim-shell-command)
(package! ef-themes)
(package! emeld)
(package! exercism)
(package! expreg)
(package! google-c-style)

(package! evil-ghostel :built-in 'prefer)
(package! ghostel :built-in 'prefer)

(package! gptel-agent)
(package! gt)
(package! journalctl-mode)
(package! ll-debug)
(package! macher :recipe (:host github :repo "kmontag/macher"))
(package! magit-todos)
(package! mixed-pitch)
(package! modus-themes)
(package! multi-magit :recipe (:host github :repo "luismbo/multi-magit"))
(package! obvious :recipe (:host github :repo "alphapapa/obvious.el"))
(package! org-block-capf :recipe (:host github :repo "xenodium/org-block-capf"))
(package! org-glossary :recipe (:host github :repo "tecosaur/org-glossary"))
(package! org-pretty-table :recipe (:host github :repo "Fuco1/org-pretty-table")) ; dired-auto-readme dependency
(package! org-view-mode)                ; dired-auto-readme dependency
(package! page-break-lines)
(package! persp-mode-tab-bar :recipe (:host github :repo "Jotham-LEC/persp-mode-tab-bar"))
(package! rainbow-mode)
(package! scopeline)
(package! surveyor :recipe (:host github :repo "mrcnski/surveyor.el"))
(package! trashed)
(package! turkish)
(package! visual-ascii-mode)
(package! ztree :recipe (:host codeberg :repo "fourier/ztree"))

;; Prefer the Nix-built viewers, so that they aren't shadowed by a second copy
;; (see `list-load-path-shadows').
(if (featurep :system 'macos)
    (package! pdf-tools :built-in 'prefer)
  (package! emureader :built-in 'prefer))
