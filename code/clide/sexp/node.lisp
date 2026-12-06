(defpackage :clide/sexp/node
  (:use :cl)
  (:export #:node
           #:make-node
           #:node-p
           #:node-kind
           #:node-start
           #:node-end
           #:node-children
           #:node-detail
           #:problem
           #:make-problem
           #:problem-position
           #:problem-kind)
  (:documentation "What a scan of s-expression text answers, whatever the
dialect: NODEs for the parts and PROBLEMs for what could not be read."))

(in-package :clide/sexp/node)


;;; Code:

(defstruct (node (:constructor make-node (kind start end children detail)))
  "A span of source text.

KIND is one of :list :vector :string :character :number :keyword
:symbol :quote :dispatch :skipped. START and END are character offsets
into the scanned text, END exclusive. CHILDREN holds the nested nodes
in source order, skipped input included. DETAIL is the reason for a
:skipped node and NIL otherwise."
  (kind nil :read-only t)
  (start 0 :read-only t)
  (end 0 :read-only t)
  (children '() :read-only t)
  (detail nil :read-only t))

(defstruct (problem (:constructor make-problem (position kind)))
  "Something the reader could not accept, with where and what."
  (position 0 :read-only t)
  (kind nil :read-only t))
