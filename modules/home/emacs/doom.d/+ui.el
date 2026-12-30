;;; $DOOMDIR/+ui.el --- Appearance and themes -*- lexical-binding: t; -*-

(setq doom-theme (if my/gui-p 'ef-eagle 'ef-dark))

;; A daemon serves both kinds of frame, so pick the theme for each new one.
(when (daemonp)
  (add-hook! 'server-after-make-frame-hook
    (defun my/theme-per-frame-h ()
      (let ((theme (if (display-graphic-p) 'ef-eagle 'ef-dark)))
        (unless (memq theme custom-known-themes)
          (load-theme theme t t))       ; load, but don't enable yet
        (unless (eq doom-theme theme)
          (mapc #'disable-theme custom-enabled-themes)
          (enable-theme theme)
          (setq doom-theme theme)
          (run-hooks 'doom-load-theme-hook))))))

;; :ui window-select settings, ignoring +numbers flag for now
(after! ace-window
  (custom-set-faces!
    '(aw-leading-char-face
      :foreground "white" :background "red"
      :weight bold :height 2.5 :box (:line-width 10 :color "red")))
  (setq aw-keys my/home-row-keys))

(after! modus-themes
  (setq modus-themes-bold-constructs t
        modus-themes-italic-constructs t
        modus-themes-mixed-fonts t
        modus-themes-variable-pitch-ui t
        modus-themes-to-toggle '(ef-eagle ef-dark)
        modus-themes-common-palette-overrides
        '((border-mode-line-active unspecified)
          (border-mode-line-inactive unspecified))))

;; Run Doom's C-SPC preview automatically in the Modus/Ef theme selectors, and
;; restore the previous theme if the prompt is aborted.
(when (modulep! :completion vertico)
  (after! modus-themes
    (defvar my/modus-themes--original nil
      "Theme that was enabled when the theme selector opened.")

    ;; Keep the "Current" group on the original theme instead of the previewed one.
    (defadvice! my/modus-themes-group-original-a (fn &rest args)
      :around #'modus-themes--group-themes
      (if my/modus-themes--original
          (cl-letf (((symbol-function 'modus-themes-get-current-theme)
                     (lambda () my/modus-themes--original)))
            (apply fn args))
        (apply fn args)))

    (defadvice! my/modus-themes-auto-preview-a (fn &rest args)
      :around #'modus-themes-select-prompt
      (if (> (minibuffer-depth) 0)     ; the preview itself re-runs the selector
          (apply fn args)
        (let* ((original (car custom-enabled-themes))
               (my/modus-themes--original original)
               previewed timer accepted)
          (unwind-protect
              (minibuffer-with-setup-hook
                  (lambda ()
                    (add-hook
                     'post-command-hook
                     (lambda ()
                       (let ((candidate (vertico--candidate)))
                         (unless (equal candidate previewed)
                           (setq previewed candidate)
                           (when timer (cancel-timer timer))
                           (setq timer
                                 (run-with-idle-timer
                                  0.2 nil
                                  (lambda ()
                                    (when-let* ((window (active-minibuffer-window)))
                                      (with-selected-window window
                                        (+vertico/embark-preview)))))))))
                     ;; Run after Vertico has updated the candidate.
                     90 t))
                (prog1 (apply fn args)
                  (setq accepted t)))
            (when timer (cancel-timer timer))
            (unless accepted
              (if original
                  (modus-themes-load-theme original)
                (mapc #'disable-theme custom-enabled-themes)))))))))

;; Modus/Ef themes colour diff-hl by background only.  Draw the bars in that
;; colour instead, and drop the background so it doesn't show beside them.
;; `custom-set-faces!' re-evaluates these specs on every theme change.
(after! diff-hl
  (custom-set-faces!
    `(diff-hl-insert :foreground ,(modus-themes-get-color-value 'bg-added-fringe t)
                     :background unspecified)
    `(diff-hl-delete :foreground ,(modus-themes-get-color-value 'bg-removed-fringe t)
                     :background unspecified)
    `(diff-hl-change :foreground ,(modus-themes-get-color-value 'bg-changed-fringe t)
                     :background unspecified)))
